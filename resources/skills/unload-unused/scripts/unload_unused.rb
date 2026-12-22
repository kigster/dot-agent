#!/usr/bin/env ruby
# frozen_string_literal: true

# Turns off every Claude Code plugin and standalone skill that no session
# transcript records as used. Nothing is deleted: a plugin is switched off in
# `enabledPlugins`, a skill in `skillOverrides`, and settings.json is backed up
# first. Standard library only, so it runs wherever the skill is installed.

require "fileutils"
require "json"
require "open3"
require "optparse"
require "time"

module UnloadUnused
  # Every skill, slash command, agent type and MCP server the transcripts
  # record as invoked, with how often.
  class Usage
    PATTERNS = {
      skill: /"skill":"([^"\\]+)"/,
      command: %r{<command-name>/([^<]+)</command-name>},
      agent: /"subagent_type":"([^"\\]+)"/,
      mcp: /"name":"mcp__([A-Za-z0-9_-]+?)__/
    }.freeze
    NAMED_KINDS = %i[skill command agent].freeze

    # @param projects_dir [String] the directory holding session transcripts
    # @return [Usage]
    def self.scan(projects_dir)
      return new([]) unless Dir.exist?(projects_dir)

      new(ripgrep_matches(projects_dir) || ruby_matches(projects_dir))
    end

    # ripgrep reads gigabytes of transcripts in seconds; nil when it is absent.
    #
    # @return [Array<String>, nil]
    def self.ripgrep_matches(projects_dir)
      patterns = PATTERNS.values.flat_map { |pattern| ["-e", pattern.source] }
      output, = Open3.capture2("rg", "--no-filename", "-o", "-N", "--no-ignore", "-g", "*.jsonl",
                               *patterns, projects_dir)
      output.lines
    rescue Errno::ENOENT
      nil
    end

    # @return [Array<String>]
    def self.ruby_matches(projects_dir)
      any_pattern = Regexp.union(PATTERNS.values)
      Dir.glob(File.join(projects_dir, "**", "*.jsonl")).flat_map do |transcript|
        File.foreach(transcript).flat_map { |line| line.scrub.to_enum(:scan, any_pattern).map { Regexp.last_match[0] } }
      end
    end

    # @param matches [Array<String>] raw matched fragments
    def initialize(matches)
      @counts = PATTERNS.keys.to_h { |kind| [kind, Hash.new(0)] }
      matches.each do |match|
        PATTERNS.each { |kind, pattern| (name = match[pattern, 1]) && @counts[kind][name] += 1 }
      end
    end

    # @param name [String] a skill, command or agent name
    # @return [Integer]
    def calls_by_name(name)
      NAMED_KINDS.sum { |kind| @counts[kind][name] }
    end

    # Calls to anything a plugin provides: `plugin:skill`, `plugin:agent`, and
    # the tools of its MCP servers (`mcp__plugin_<plugin>_<server>__tool`).
    #
    # @param plugin_name [String]
    # @return [Integer]
    def calls_into_plugin(plugin_name)
      named = NAMED_KINDS.sum { |kind| sum_with_prefix(@counts[kind], "#{plugin_name}:") }
      named + sum_with_prefix(@counts[:mcp], "plugin_#{plugin_name}_")
    end

    # @return [Array<String>] every skill, command and agent name used at least once
    def used_names
      NAMED_KINDS.flat_map { |kind| @counts[kind].keys }.uniq
    end

    private

    def sum_with_prefix(counts, prefix)
      counts.sum { |name, count| name.start_with?(prefix) ? count : 0 }
    end
  end

  Plugin = Struct.new(:id, :name, :path, :installed_at)

  # What is loaded today: enabled plugins (installed from a marketplace or
  # synced from claude.ai) and standalone skills not already switched off.
  class Inventory
    UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
    SKIPPED_SKILL_ENTRIES = %w[synced].freeze

    # @param claude_dir [String]
    # @param settings [Hash] parsed settings.json
    def initialize(claude_dir, settings)
      @claude_dir = claude_dir
      @enabled = settings.fetch("enabledPlugins", {})
      @overrides = settings.fetch("skillOverrides", {})
    end

    # @return [Array<Plugin>]
    def plugins
      (marketplace_plugins + synced_plugins).uniq(&:id).sort_by(&:id)
    end

    # @return [Array<String>] names of standalone skills still listed
    def skills
      skills_dir = File.join(@claude_dir, "skills")
      return [] unless Dir.exist?(skills_dir)

      Dir.children(skills_dir).sort.select do |name|
        !name.start_with?(".") && !SKIPPED_SKILL_ENTRIES.include?(name) && @overrides[name] != "off" &&
          File.exist?(File.join(skills_dir, name, "SKILL.md"))
      end
    end

    # @param name [String] a standalone skill
    # @return [Time] when its entry appeared under skills/
    def skill_installed_at(name)
      File.lstat(File.join(@claude_dir, "skills", name)).mtime
    end

    # A plugin that works without being called by name (hooks, a language
    # server) leaves no trace in transcripts, so absence of calls proves nothing.
    #
    # @param plugin [Plugin]
    # @return [Boolean]
    def passive?(plugin)
      return true if plugin.name.end_with?("-lsp")
      return false unless plugin.path

      Dir.exist?(File.join(plugin.path, "hooks")) || File.exist?(File.join(plugin.path, ".lsp.json")) ||
        manifest(plugin.path).keys.intersect?(%w[hooks lspServers])
    end

    private

    def marketplace_plugins
      records = read_json(File.join(@claude_dir, "plugins", "installed_plugins.json")).fetch("plugins", {})
      records.filter_map do |id, installs|
        user_install = installs.find { |install| install["scope"] == "user" }
        next unless @enabled[id] == true || (!@enabled.key?(id) && user_install)

        install = user_install || installs.first || {}
        installed_at = install["installedAt"] && Time.parse(install["installedAt"])
        Plugin.new(id, id.split("@").first, install["installPath"], installed_at)
      end
    end

    def synced_plugins
      Dir.glob(File.join(@claude_dir, "plugins", "synced", "*", "*")).sort.filter_map do |path|
        next unless File.directory?(path)

        name = manifest(path)["name"] || File.basename(path).sub(/~g\d+\z/, "")
        id = "#{name}@synced"
        Plugin.new(id, name, path) unless name.match?(UUID) || @enabled[id] == false
      end
    end

    def manifest(path)
      [File.join(path, ".claude-plugin", "plugin.json"), File.join(path, "plugin.json")].each do |file|
        return read_json(file) if File.exist?(file)
      end
      {}
    end

    def read_json(file)
      File.exist?(file) ? JSON.parse(File.read(file)) : {}
    rescue JSON::ParserError
      {}
    end
  end

  # Names the user's instruction files rely on, and names kept on request.
  class Protection
    # @param instruction_files [Array<String>] CLAUDE.md, AGENTS.md and the like
    # @param keep_globs [Array<String>]
    def initialize(instruction_files, keep_globs)
      @instructions = instruction_files.select { |file| File.exist?(file) }.to_h { |file| [file, File.read(file)] }
      @keep_globs = keep_globs
    end

    # @param names [Array<String>] every spelling of the item (name, plugin id)
    # @return [String, nil] why the item must stay loaded
    def reason(*names)
      glob = @keep_globs.find { |pattern| names.any? { |name| File.fnmatch?(pattern, name) } }
      return "kept by #{glob}" if glob

      file = @instructions.find { |_, text| names.any? { |name| text.match?(mention(name)) } }&.first
      "named in #{File.basename(file)}" if file
    end

    private

    # `name`, /name or plugin:name, and not the start of a longer name such as
    # `name-*` or `name-review`.
    def mention(name)
      %r{[`/:]#{Regexp.escape(name)}(?![\w*-])}
    end
  end

  Verdict = Struct.new(:kind, :id, :unload, :reason)

  # Decides, item by item, whether it is unloaded and says why.
  class Classifier
    # @param inventory [Inventory]
    # @param usage [Usage]
    # @param protection [Protection]
    # @param grace_days [Integer] an item installed more recently is too new to judge
    def initialize(inventory, usage, protection, grace_days:)
      @inventory = inventory
      @usage = usage
      @protection = protection
      @grace_days = grace_days
    end

    # @return [Array<Verdict>]
    def verdicts
      @inventory.plugins.map { |plugin| plugin_verdict(plugin) } + @inventory.skills.map { |name| skill_verdict(name) }
    end

    private

    def plugin_verdict(plugin)
      calls = @usage.calls_into_plugin(plugin.name)
      reason = if calls.positive? then "used #{calls} times"
               elsif @inventory.passive?(plugin) then "works through hooks or a language server"
               else too_new(plugin.installed_at) || @protection.reason(plugin.name, plugin.id)
               end
      Verdict.new(:plugin, plugin.id, reason.nil?, reason || "never used")
    end

    def skill_verdict(name)
      calls = @usage.calls_by_name(name)
      reason = if calls.positive? then "used #{calls} times"
               elsif (sibling = used_sibling(name)) then "belongs to #{sibling}, which is used"
               else too_new(@inventory.skill_installed_at(name)) || @protection.reason(name)
               end
      Verdict.new(:skill, name, reason.nil?, reason || "never used")
    end

    # Synced plugins carry no install date, so they get no grace period.
    def too_new(installed_at)
      return unless installed_at

      days = ((Time.now - installed_at) / 86_400).floor
      "installed #{days} days ago, too new to judge" if days < @grace_days
    end

    # `openlanes-run` is part of `openlanes`: a used skill keeps its family.
    def used_sibling(name)
      @usage.used_names.find { |used| name.start_with?("#{used}-") }
    end
  end

  # Reads, backs up and rewrites settings.json.
  class Settings
    BACKUP_INFIX = ".unload-unused-backup."

    attr_reader :path

    # @param path [String]
    def initialize(path)
      @path = path
    end

    # @return [Hash]
    def read
      File.exist?(@path) ? JSON.parse(File.read(@path)) : {}
    end

    # @param verdicts [Array<Verdict>] the items to switch off
    # @return [String] the backup written before the change
    def unload(verdicts)
      settings = read
      backup = "#{@path}#{BACKUP_INFIX}#{Time.now.strftime('%Y-%m-%d.%H%M%S')}"
      FileUtils.cp(@path, backup) if File.exist?(@path)
      verdicts.each do |verdict|
        key, value = verdict.kind == :plugin ? ["enabledPlugins", false] : %w[skillOverrides off]
        (settings[key] ||= {})[verdict.id] = value
      end
      write(settings)
      backup
    end

    # @return [String, nil] the backup that was put back, if there was one
    def restore_backup
      backup = Dir.glob("#{@path}#{BACKUP_INFIX}*").max
      FileUtils.cp(backup, @path) if backup
      backup
    end

    private

    def write(settings)
      temporary = "#{@path}.tmp"
      File.write(temporary, "#{JSON.pretty_generate(settings)}\n")
      File.rename(temporary, @path)
    end
  end

  # The command line: report, then unload unless asked for a dry run.
  class CLI
    # @param arguments [Array<String>]
    # @param output [IO]
    def initialize(arguments, output: $stdout)
      @output = output
      @options = { claude_dir: ENV.fetch("CLAUDE_CONFIG_DIR", File.expand_path("~/.claude")), keep: [], instructions: [], grace_days: 14 }
      parser.parse!(arguments.dup)
    end

    # @return [Integer] exit status
    def run
      settings = Settings.new(File.join(@options[:claude_dir], "settings.json"))
      return restore(settings) if @options[:restore_backup]

      verdicts = classify(settings)
      report(verdicts)
      unloaded = verdicts.select(&:unload)
      if @options[:dry_run] || unloaded.empty?
        @output.puts "\nNothing changed#{' (dry run)' if @options[:dry_run]}."
      else
        @output.puts "\nUnloaded #{unloaded.size} items in #{settings.path}",
                     "Backup: #{settings.unload(unloaded)}",
                     "Takes effect in new sessions. Undo with --restore-backup."
      end
      0
    end

    private

    def parser
      OptionParser.new do |opts|
        opts.banner = "Usage: unload_unused.rb [options]"
        opts.on("-n", "--dry-run", "Print what would be unloaded, change nothing") { @options[:dry_run] = true }
        opts.on("--keep GLOB", "Keep any skill or plugin matching GLOB (repeatable)") { |glob| @options[:keep] << glob }
        opts.on("--instructions FILE", "Also keep what FILE names (repeatable)") { |file| @options[:instructions] << file }
        opts.on("--grace-days DAYS", Integer, "Keep anything installed in the last DAYS days (default 14)") do |days|
          @options[:grace_days] = days
        end
        opts.on("--claude-dir DIR", "Claude Code directory (default ~/.claude)") { |dir| @options[:claude_dir] = dir }
        opts.on("--restore-backup", "Put back the settings.json saved by the last run") { @options[:restore_backup] = true }
      end
    end

    def classify(settings)
      claude_dir = @options[:claude_dir]
      keep_file = File.join(claude_dir, "unload-unused.keep")
      kept = @options[:keep] + (File.exist?(keep_file) ? File.readlines(keep_file, chomp: true).grep(/\A[^#\s]/) : [])
      instructions = [File.join(claude_dir, "CLAUDE.md"), File.expand_path("~/.agents/AGENTS.md")] + @options[:instructions]
      Classifier.new(Inventory.new(claude_dir, settings.read), Usage.scan(File.join(claude_dir, "projects")),
                     Protection.new(instructions, kept), grace_days: @options[:grace_days]).verdicts
    end

    def report(verdicts)
      transcripts = Dir.glob(File.join(@options[:claude_dir], "projects", "**", "*.jsonl"))
      since = transcripts.filter_map { |file| modified_at(file) }.min&.strftime("%Y-%m-%d") || "never"
      @output.puts "Evidence: #{transcripts.size} transcripts, oldest #{since}. Older use is invisible."
      verdicts.group_by { |verdict| [verdict.unload ? "UNLOAD" : "KEEP", verdict.kind] }.sort.reverse_each do |(action, kind), group|
        @output.puts "\n#{action} #{group.size} #{kind}s"
        group.each { |verdict| @output.puts format("  %-55<id>s %<reason>s", id: verdict.id, reason: verdict.reason) }
      end
    end

    # Live sessions rotate transcripts, so one can vanish after it was listed.
    def modified_at(file)
      File.mtime(file)
    rescue Errno::ENOENT
      nil
    end

    def restore(settings)
      backup = settings.restore_backup
      @output.puts(backup ? "Restored #{settings.path} from #{backup}" : "No backup found beside #{settings.path}")
      backup ? 0 : 1
    end
  end
end

exit UnloadUnused::CLI.new(ARGV).run if $PROGRAM_NAME == __FILE__
