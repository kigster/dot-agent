#!/usr/bin/env ruby
# frozen_string_literal: true

# Turns off every Claude Code plugin and standalone skill that no session
# transcript records as used. Nothing is deleted: a plugin is switched off in
# `enabledPlugins`, a skill in `skillOverrides`, and settings.json is backed up
# first. Without any record of use it changes nothing. Standard library only, so
# it runs wherever the skill is installed.

require "fileutils"
require "json"
require "open3"
require "optparse"
require "time"

module UnloadUnused
  # What stops a run, told in one line.
  class Error < StandardError; end

  module_function

  # @param text [String]
  # @param file [String] where it came from
  # @return [Hash]
  # @raise [Error] naming the file, when it does not hold a JSON object
  def parse_object(text, file)
    raise Error, "#{file} is empty" if text.strip.empty?

    parsed = JSON.parse(text)
    parsed.is_a?(Hash) ? parsed : raise(Error, "#{file} does not hold a JSON object")
  rescue JSON::ParserError => e
    raise Error, "#{file} is not valid JSON: #{e.message.lines.first.strip}"
  end

  # @param settings [Hash]
  # @param key [String] a section; null counts as absent
  # @return [Hash]
  # @raise [Error] when it is something else
  def section(settings, key)
    value = settings[key] || {}
    value.is_a?(Hash) ? value : raise(Error, "#{key} in settings.json is not a JSON object")
  end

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

    # @param projects_dir [String]
    # @return [Array<String>] every transcript, in a linked directory too
    # @raise [Error] when a directory cannot be read: its transcripts would be missing evidence
    def self.transcripts(projects_dir)
      directories = ["."] + Dir.glob("*/**/", base: projects_dir)
      closed = directories.map { |name| File.join(projects_dir, name) }
                          .find { |path| File.exist?(path) && !(File.readable?(path) && File.executable?(path)) }
      raise Error, "cannot read the transcripts in #{closed}" if closed

      Dir.glob(["*.jsonl", "*/**/*.jsonl"], base: projects_dir).map { |name| File.join(projects_dir, name) }
    end

    # ripgrep reads gigabytes of transcripts in seconds; nil when it is absent
    # or fails, since what it printed by then may be only part of the evidence.
    #
    # @return [Array<String>, nil]
    def self.ripgrep_matches(projects_dir)
      patterns = PATTERNS.values.flat_map { |pattern| ["-e", pattern.source] }
      output, _errors, status = Open3.capture3("rg", "--no-config", "--no-filename", "-o", "-N", "--no-ignore", "--follow",
                                               "--text", "-g", "*.jsonl", *patterns, projects_dir)
      output.scrub.lines if [0, 1].include?(status.exitstatus) # 1: nothing matched
    rescue Errno::ENOENT
      nil
    end

    # @return [Array<String>]
    def self.ruby_matches(projects_dir)
      any_pattern = Regexp.union(PATTERNS.values)
      transcripts(projects_dir).flat_map do |transcript|
        File.foreach(transcript).flat_map { |line| line.scrub.to_enum(:scan, any_pattern).map { Regexp.last_match[0] } }
      rescue Errno::ENOENT # a live session rotated it
        []
      end
    end

    # @param matches [Array<String>] raw matched fragments
    def initialize(matches)
      @counts = PATTERNS.keys.to_h { |kind| [kind, Hash.new(0)] }
      matches.each do |match|
        PATTERNS.each { |kind, pattern| (name = match[pattern, 1]) && @counts[kind][name] += 1 }
      end
    end

    # @return [Boolean] whether the transcripts record nothing at all
    def empty?
      @counts.values.all?(&:empty?)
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
      @enabled = UnloadUnused.section(settings, "enabledPlugins")
      @overrides = UnloadUnused.section(settings, "skillOverrides")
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

    # Both names invoke a skill: its directory's, and the `name` in its
    # frontmatter when that differs.
    #
    # @param name [String] a standalone skill
    # @return [Array<String>] the directory name first
    def skill_names(name)
      text = File.read(File.join(@claude_dir, "skills", name, "SKILL.md"), encoding: "UTF-8").scrub
      frontmatter = text[/\A---\s*\n(.*?)^---\s*$/m, 1].to_s
      [name, frontmatter[/^name:[ \t]*["']?([^"'\s#]+)/, 1]].compact.uniq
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
      records = read_json(File.join(@claude_dir, "plugins", "installed_plugins.json"))["plugins"] || {}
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
      File.exist?(file) ? UnloadUnused.parse_object(File.read(file, encoding: "UTF-8"), file) : {}
    rescue Error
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
      names = @inventory.skill_names(name)
      calls = names.sum { |spelling| @usage.calls_by_name(spelling) }
      reason = if calls.positive? then "used #{calls} times"
               elsif (sibling = used_sibling(names)) then "belongs to #{sibling}, which is used"
               else too_new(@inventory.skill_installed_at(name)) || @protection.reason(*names)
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
    def used_sibling(names)
      @usage.used_names.find { |used| names.any? { |name| name.start_with?("#{used}-") } }
    end
  end

  # Reads, backs up and rewrites settings.json. Each run leaves a record of the
  # entries it changed and what they held, so an undo touches nothing else.
  class Settings
    BACKUP_INFIX = ".unload-unused-backup."
    RECORD_INFIX = ".unload-unused-run."
    UNDONE_SUFFIX = ".undone"
    OFF = { "enabledPlugins" => false, "skillOverrides" => "off" }.freeze

    attr_reader :path

    # @param path [String]
    def initialize(path)
      @path = path
    end

    # @return [Hash]
    def read
      parse(content)
    end

    # @param verdicts [Array<Verdict>] the items to switch off
    # @return [String, nil] the backup written before the change; nil when there was no file to save
    def unload(verdicts)
      before = content
      settings = parse(before)
      previous = switch_off(settings, verdicts)
      stamp = Time.now.strftime("%Y-%m-%d.%H%M%S.%6N")
      backup = "#{@path}#{BACKUP_INFIX}#{stamp}" if before
      record = "#{@path}#{RECORD_INFIX}#{stamp}"
      removing_on_failure(backup, record) do
        create(backup, before) if backup
        create(record, "#{JSON.pretty_generate(previous)}\n")
        write(settings, before)
      end
      backup
    end

    # @return [String, nil] the record of the last run not undone yet
    def last_run
      saved(RECORD_INFIX).reject { |file| file.end_with?(UNDONE_SUFFIX) }.max
    end

    # @return [String, nil] the last saved copy of the whole file
    def last_backup
      saved(BACKUP_INFIX).max
    end

    # What an undo puts back: the entries of a run that still hold what the
    # run wrote. One changed since is a later choice, and stays.
    #
    # @param record [String]
    # @param settings [Hash]
    # @return [Array<Array(String, String, Object)>] section, id and earlier value, nil for an absent entry
    def undoable(record, settings = read)
      previous = UnloadUnused.parse_object(File.read(record, encoding: "UTF-8"), record)
      OFF.flat_map do |key, off|
        current = UnloadUnused.section(settings, key)
        UnloadUnused.section(previous, key).filter_map { |id, value| [key, id, value] if current[id] == off }
      end
    end

    # @param record [String]
    # @return [Array] what was put back, as {#undoable} lists it
    def undo(record)
      before = content
      settings = parse(before)
      entries = undoable(record, settings)
      entries.each do |key, id, value|
        value.nil? ? settings[key].delete(id) : settings[key][id] = value
      end
      entries.map(&:first).uniq.each { |key| settings.delete(key) if settings[key].empty? }
      write(settings, before) if entries.any?
      File.rename(record, "#{record}#{UNDONE_SUFFIX}")
      entries
    end

    private

    # @return [String, nil] nil when there is no file
    def content
      File.read(@path, encoding: "UTF-8") if File.exist?(@path)
    end

    def parse(text)
      text ? UnloadUnused.parse_object(text, @path) : {}
    end

    # @return [Hash] section => id => the value it held, nil for none
    def switch_off(settings, verdicts)
      verdicts.each_with_object({}) do |verdict, previous|
        key = verdict.kind == :plugin ? "enabledPlugins" : "skillOverrides"
        settings[key] = UnloadUnused.section(settings, key)
        (previous[key] ||= {})[verdict.id] = settings[key][verdict.id]
        settings[key][verdict.id] = OFF.fetch(key)
      end
    end

    # Writes beside the file itself, so a link to it stays a link.
    def write(settings, before)
      target = File.realdirpath(@path)
      temporary = "#{target}.unload-unused.#{Process.pid}"
      create(temporary, "#{JSON.pretty_generate(settings)}\n")
      raise Error, "#{@path} changed while this ran. Nothing was changed; run it again" unless content == before

      File.rename(temporary, target)
    ensure
      FileUtils.rm_f(temporary) if temporary
    end

    # A new file with the mode of settings.json, whose `env` often holds tokens.
    def create(file, text)
      File.open(file, File::WRONLY | File::CREAT | File::EXCL, 0o600) do |io|
        io.chmod(File.stat(@path).mode & 0o777) if File.exist?(@path)
        io.write(text)
      end
    end

    def removing_on_failure(*files)
      done = false
      yield
      done = true
    ensure
      FileUtils.rm_f(files.compact) unless done
    end

    def saved(infix)
      directory, name = File.split(@path)
      return [] unless Dir.exist?(directory)

      Dir.children(directory).select { |file| file.start_with?("#{name}#{infix}") }.map { |file| File.join(directory, file) }
    end
  end

  # The command line: report, then unload unless asked for a dry run.
  class CLI
    # @param arguments [Array<String>]
    # @param output [IO]
    # @param errors [IO]
    # @return [Integer] exit status: 0 done, 1 stopped, 64 a wrong command line
    def self.start(arguments, output: $stdout, errors: $stderr)
      new(arguments, output: output).run
    rescue OptionParser::ParseError => e
      errors.puts "unload_unused.rb: #{e.message} (see --help)"
      64
    rescue Error, SystemCallError => e
      errors.puts "unload_unused.rb: #{e.message}"
      1
    end

    # @param arguments [Array<String>]
    # @param output [IO]
    def initialize(arguments, output: $stdout)
      @output = output
      @options = { claude_dir: ENV.fetch("CLAUDE_CONFIG_DIR", File.expand_path("~/.claude")), keep: [], instructions: [], grace_days: 14 }
      extra = parser.parse(arguments)
      raise OptionParser::NeedlessArgument, extra.first if extra.any?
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
        backup = settings.unload(unloaded)
        @output.puts "\nUnloaded #{unloaded.size} items in #{settings.path}",
                     backup ? "Backup: #{backup}" : "No backup: there was no settings.json before.",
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
        opts.on("--restore-backup", "Undo the last run, keeping every later edit") { @options[:restore_backup] = true }
      end
    end

    def classify(settings)
      claude_dir = @options[:claude_dir]
      missing = @options[:instructions].find { |file| !File.exist?(file) }
      raise Error, "no such file: #{missing}" if missing

      keep_file = File.join(claude_dir, "unload-unused.keep")
      kept = @options[:keep] + (File.exist?(keep_file) ? File.readlines(keep_file, chomp: true).grep(/\A[^#\s]/) : [])
      instructions = [File.join(claude_dir, "CLAUDE.md"), File.expand_path("~/.agents/AGENTS.md")] + @options[:instructions]
      Classifier.new(Inventory.new(claude_dir, settings.read), evidence,
                     Protection.new(instructions, kept), grace_days: @options[:grace_days]).verdicts
    end

    # @return [Usage]
    # @raise [Error] when no use is recorded: that shows nothing about what is unused
    def evidence
      usage = Usage.scan(projects_dir)
      return usage unless usage.empty?

      raise Error, "the #{Usage.transcripts(projects_dir).size} transcripts under #{projects_dir} record no use of anything, " \
                   "which does not show what is unused. Nothing changed"
    end

    def projects_dir
      File.join(@options[:claude_dir], "projects")
    end

    def report(verdicts)
      transcripts = Usage.transcripts(projects_dir)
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
      record = settings.last_run
      return nothing_to_undo(settings) unless record

      entries = @options[:dry_run] ? settings.undoable(record) : settings.undo(record)
      entries.each do |key, id, value|
        @output.puts format("  %-55<id>s %<value>s", id: id, value: value.nil? ? "no entry in #{key}" : "#{key}: #{value.inspect}")
      end
      @output.puts "#{@options[:dry_run] ? 'Would put back' : 'Put back'} #{entries.size} entries in #{settings.path}, from #{record}"
      0
    end

    def nothing_to_undo(settings)
      backup = settings.last_backup
      @output.puts "No run to undo beside #{settings.path}"
      @output.puts "The last saved copy of the whole file is #{backup}" if backup
      1
    end
  end
end

exit UnloadUnused::CLI.start(ARGV) if $PROGRAM_NAME == __FILE__
