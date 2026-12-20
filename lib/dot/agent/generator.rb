# frozen_string_literal: true

require "fileutils"
require "shellwords"
require "yaml"

module Dot
  module Agent
    # Creates a personal profile: a new git repository holding the
    # configuration `install` reads, the owner's instructions and context, and
    # empty src/skills and src/plugins for private resources.
    #
    # It never writes over anything: a destination that exists and is not an
    # empty directory is refused before a question is asked. It runs no
    # installer and copies none of the gem's skills; those reach a machine
    # through the profile's `bundled: true` source. A dry run asks and checks
    # everything, then lists what it would write.
    #
    # @example
    #   Dot::Agent::Generator.new(paths:, reporter:, prompt: nil).call(flow: "minimal")
    class Generator
      # @return [Hash{String => String}] one line of instructions per
      #   executable a generated profile may install, so the profile's
      #   AGENTS.md mentions only tools the profile actually installs
      TOOL_NOTES = {
        "agent-lock" => "When several agents share one checkout, claim a file with `alock acquire <path> \"<why>\"` " \
                        "before editing it, and release it with `alock release <path>` when done.",
        "openlanes" => "A project with a `.plans/` directory is driven by `openlanes` (`ol`): " \
                       "read the plan folder before changing what it covers."
      }.freeze

      # @param paths [Paths] `profile` is where the profile goes
      # @param reporter [Reporter]
      # @param prompt [#yes?, #select, nil] asks at a terminal; nil when there is none
      # @param runner [Sources::Runner] runs `git init`
      def initialize(paths:, reporter:, prompt:, runner: Sources::Runner.new)
        @paths = paths
        @reporter = reporter
        @prompt = prompt
        @runner = runner
      end

      # @param flow [String, nil] curated, custom or minimal; nil asks, or reads the answers file
      # @param answers [String, nil] a YAML file of answers, or a whole configuration to use as it is
      # @param yes [Boolean] take each default instead of asking
      # @param dry_run [Boolean] write nothing, list what would be written
      # @param announce [Boolean] print the next steps; false when publishing prints its own
      # @return [void]
      # @raise [ConfigError] when the destination is taken, an answer is wrong,
      #   or the configuration would not validate
      # @raise [UsageError] when a question must be asked and there is no terminal
      def call(flow: nil, answers: nil, yes: false, dry_run: false, announce: true)
        free!
        git!
        config = configuration(flow:, answers:, yes:)
        ConfigurationSchema.new(paths.config_schema).validate!(config)
        Sources.validate(config)
        dry_run ? preview : create(config)
        next_steps(dry_run) if announce
      end

      private

      # @return [Paths]
      attr_reader :paths

      # @return [Reporter]
      attr_reader :reporter

      # @return [#yes?, #select, nil]
      attr_reader :prompt

      # @return [Sources::Runner]
      attr_reader :runner

      # @return [String] the profile directory, `~/…` when under $HOME
      def label = Sources::Labels.new(work: paths.work, home: paths.home).tilde(paths.profile)

      # @return [void]
      # @raise [ConfigError] when anything but an empty directory is there
      def free!
        target = paths.profile
        return unless File.exist?(target) || File.symlink?(target)
        return if File.directory?(target) && !File.symlink?(target) && Dir.empty?(target)

        raise ConfigError, "#{label} already exists; generate never writes over it. " \
                           "Move it aside, or pass --directory DIR for a new one"
      end

      # @return [void]
      # @raise [ConfigError] when git cannot run, before anything is written
      def git!
        _out, _err, status = runner.capture("git", "--version")
        raise ConfigError, "git --version failed; a profile is a git repository, so generate needs git" unless status.success?
      rescue SystemCallError
        raise ConfigError, "git is not on PATH; a profile is a git repository, so generate needs git"
      end

      # @param flow [String, nil]
      # @param answers [String, nil]
      # @param yes [Boolean]
      # @return [Hash]
      # @raise [ConfigError]
      def configuration(flow:, answers:, yes:)
        given = read_answers(answers)
        return given if whole_configuration?(given)

        Questionnaire.new(example: YAML.safe_load_file(paths.example_config), prompt:).call(flow:, answers: given, yes:)
      end

      # @param file [String, nil]
      # @return [Hash]
      # @raise [ConfigError]
      def read_answers(file)
        return {} unless file

        given = YAML.safe_load_file(file) || {}
        raise ConfigError, "#{file}: expected a mapping of answers, or a whole configuration" unless given.is_a?(Hash)

        given
      rescue Psych::Exception, SystemCallError => e
        raise ConfigError, "#{file}: #{e.message}"
      end

      # An answers file that carries `sources:` or `agents:`, or lists its
      # executables, is a configuration someone already wrote: it is used as
      # it is, once it validates.
      #
      # @param given [Hash]
      # @return [Boolean]
      def whole_configuration?(given)
        given.key?("sources") || given.key?("agents") || given["executables"].is_a?(Array)
      end

      # @return [Array<String>] every file the profile starts with, relative to it
      def files
        template = Dir.glob("**/*", File::FNM_DOTMATCH, base: paths.profile_template)
                      .select { File.file?(File.join(paths.profile_template, it)) }
        (template + ["config/configuration.yml", "config/configuration.schema.json"]).uniq.sort
      end

      # @return [void]
      def preview
        reporter.note("dry run: nothing written")
        reporter.ok("would create #{label}, a git repository holding:")
        files.each { reporter.say("    #{it}") }
      end

      # The profile is a git repository or nothing: when any step fails, the
      # directory this made is removed, so a retry is not refused as taken.
      #
      # @param config [Hash]
      # @return [void]
      def create(config)
        made = !File.exist?(paths.profile)
        FileUtils.mkdir_p(paths.profile)
        File.chmod(0o700, paths.profile)
        _out, err, status = runner.capture("git", "init", "--quiet", paths.profile)
        raise ConfigError, "git init #{label} failed: #{err.strip}" unless status.success?

        FileUtils.cp_r(File.join(paths.profile_template, "."), paths.profile)
        FileUtils.cp(paths.config_schema, File.dirname(paths.config_file))
        File.write(paths.config_file, "# yaml-language-server: $schema=./configuration.schema.json\n#{YAML.dump(config)}")
        File.write(paths.additions, instructions(config))
        reporter.ok("created #{label}")
      rescue StandardError, SignalException
        made ? FileUtils.rm_rf(paths.profile) : FileUtils.rm_rf(Dir.children(paths.profile).map { File.join(paths.profile, it) })
        raise
      end

      # @param config [Hash]
      # @return [String] the profile's AGENTS.md: the template, plus a note on
      #   each tool this profile installs that agents should know how to use
      def instructions(config)
        text = File.read(File.join(paths.profile_template, "config", "AGENTS.md"))
        notes = config.fetch("executables", []).filter_map { TOOL_NOTES[it["name"]] }
        return text if notes.empty?

        "#{text.rstrip}\n\n## Tools this profile installs\n\n#{notes.map { "- #{it}" }.join("\n")}\n"
      end

      # @param dry_run [Boolean]
      # @return [void]
      def next_steps(dry_run)
        reporter.note("configuration: #{label}/config/configuration.yml")
        return if dry_run

        dir = paths.profile.shellescape
        flag = paths.default_profile? ? "" : " --profile #{dir}"
        reporter.say
        reporter.note("next: commit it, then edit and install from it")
        ["git -C #{dir} add -A && git -C #{dir} commit -m 'Start my dot-agent profile'",
         "dota configure#{flag}", "dota install#{flag} --dry-run", "dota install#{flag}"]
          .each { reporter.say("    #{it}") }
      end
    end
  end
end
