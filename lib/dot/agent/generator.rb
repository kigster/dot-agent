# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    # Creates a personal profile: a new git repository holding the files of
    # `resources/profile/` (the marker, the owner's instructions and context,
    # empty src/skills and src/plugins) and a copy of the schema. It writes no
    # configuration: `dota configure` does.
    #
    # It never writes over anything: a destination that exists and is not an
    # empty directory is refused before anything is written. A dry run checks
    # the same, then lists what it would write.
    #
    # @example
    #   Dot::Agent::Generator.new(paths:, reporter:).call(dry_run: false)
    class Generator
      # @param paths [Paths] `profile` is where the profile goes
      # @param reporter [Reporter]
      # @param runner [Sources::Runner] runs `git init`
      def initialize(paths:, reporter:, runner: Sources.runner)
        @paths = paths
        @reporter = reporter
        @runner = runner
      end

      # @param dry_run [Boolean] write nothing, list what would be written
      # @return [void]
      # @raise [ConfigError] when the destination is taken, or git cannot run
      def call(dry_run: false)
        free!
        git!
        dry_run ? preview : create
      end

      private

      # @return [Paths]
      attr_reader :paths

      # @return [Reporter]
      attr_reader :reporter

      # @return [Sources::Runner]
      attr_reader :runner

      # @return [String] the profile directory, `~/…` when under $HOME
      def label = Sources.label(paths)

      # @return [void]
      # @raise [ConfigError] when anything but an empty directory is there
      def free!
        return if NewDirectory.new(paths.profile).free?

        raise ConfigError, "#{label} already exists; generate never writes over it. " \
                           "Move it aside, or pass a DIRECTORY for a new one"
      end

      # @return [void]
      # @raise [ConfigError] when git cannot run, before anything is written
      def git!
        _out, _err, status = runner.capture("git", "--version")
        raise ConfigError, "git --version failed; a profile is a git repository, so generate needs git" unless status.success?
      rescue Errno::ENOENT
        raise ConfigError, "git is not on PATH; a profile is a git repository, so generate needs git"
      rescue SystemCallError => e
        raise ConfigError, "cannot run git: #{e.message}; a profile is a git repository, so generate needs git"
      end

      # @return [Array<String>] every file the profile starts with, relative to it
      def files
        template = Dir.glob("**/*", File::FNM_DOTMATCH, base: paths.profile_template)
                      .select { File.file?(File.join(paths.profile_template, it)) }
        (template + ["config/configuration.schema.json"]).uniq.sort
      end

      # @return [void]
      def preview
        reporter.note("dry run: nothing written")
        reporter.ok("would create #{label}, a git repository holding:")
        files.each { reporter.say("    #{it}") }
      end

      # The profile is a git repository or nothing: when any step fails, or a
      # signal ends the run, the disk is put back as it was, so a retry is not
      # refused as taken.
      #
      # @return [void]
      # @raise [ConfigError] when git or the disk refuses a step
      # @raise [SignalException]
      def create
        destination = NewDirectory.new(paths.profile)
        write(destination)
        reporter.ok("created #{label}")
      rescue StandardError, SignalException => e
        destination&.remove
        raise unless e.is_a?(SystemCallError)

        raise ConfigError, "cannot create #{label}: #{e.message}"
      end

      # @param destination [NewDirectory]
      # @return [void]
      # @raise [ConfigError, SystemCallError]
      def write(destination)
        destination.create
        _out, err, status = runner.capture("git", "init", "--quiet", paths.profile)
        raise ConfigError, "git init #{label} failed: #{err.strip}" unless status.success?

        # An `init.templateDir` may hold a configuration whose `core.worktree`
        # names another directory: its files would be committed and published.
        OwnRepository.verify!(paths.profile, runner:, remedy: "look for core.worktree in the template `git config init.templateDir` names")

        FileUtils.cp_r(File.join(paths.profile_template, "."), paths.profile)
        FileUtils.cp(paths.config_schema, File.dirname(paths.config_file))
      end
    end
  end
end
