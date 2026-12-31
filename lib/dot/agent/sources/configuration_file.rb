# frozen_string_literal: true

require "fileutils"
require "json"
require "yaml"

module Dot
  module Agent
    class Sources
      # The profile's configuration, found and checked before anything reads it.
      #
      # A profile is a directory with a marker, `.dot-agent.yml`, and a
      # `config/configuration.yml`. Nothing else is read. Every refusal here
      # happens before any installer runs or any file is written.
      class ConfigurationFile
        # @return [Hash{String => Object}] what the marker holds, exactly
        MARKER = { "schema_version" => 1, "type" => "personal-profile" }.freeze

        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param runner [Runner] runs `git status` for {#modified?}
        def initialize(paths:, reporter:, runner:)
          @paths = paths
          @reporter = reporter
          @runner = runner
          @labels = Labels.new(work: paths.work, home: paths.home)
        end

        # @return [String] the configuration in the profile
        def path = paths.config_file

        # @param file [String]
        # @return [String] `~/…` when under $HOME
        def label(file = path) = labels.tilde(file)

        # @return [Configuration] the profile's configuration, read and checked
        # @raise [ConfigError] with the file's name in front of what is wrong
        def load
          ready!
          context = SafePath.child!(File.realpath(paths.profile), "context")
          SafePath.tree!(context) if File.exist?(context)
          read
        end

        # Refuses anything that is not a valid profile with a configuration,
        # saying what to do.
        #
        # @return [void]
        # @raise [ConfigError] for a missing profile, a missing or wrong
        #   marker, a link where a profile file should be, or no configuration
        def ready!
          profile!
          lost! unless File.file?(path)
        end

        # @return [Boolean] whether the profile has no configuration yet; false for one that is there and cannot be read
        def unwritten?
          File.lstat(path)
          false
        rescue Errno::ENOENT
          true
        rescue SystemCallError
          false
        end

        # Refuses anything that is not a profile; a profile with no
        # configuration yet passes, since writing one is what `configure` does.
        #
        # @return [void]
        # @raise [ConfigError] for a missing profile, a missing or
        #   wrong marker, or a link where a profile file should be
        def profile!
          missing! unless File.directory?(paths.profile)
          # The profile itself may be a link to wherever its repository is
          # checked out; what is inside it is read as it is, never followed.
          [paths.marker, File.dirname(path), path, paths.additions].each do |item|
            raise ConfigError, "#{labels.tilde(item)} is a symbolic link; a profile holds real files" if File.symlink?(item)
          end
          unmarked! unless File.file?(paths.marker) && YAML.safe_load_file(paths.marker) == MARKER
        rescue Psych::Exception => e
          raise ConfigError, "#{labels.tilde(paths.marker)} is not YAML: #{e.message}"
        end

        # Uncommitted edits are installed, and said, so a configuration tried
        # on one machine is not mistaken for the one every machine pulls.
        #
        # @return [Boolean] whether config/configuration.yml differs from what git has committed
        def modified?
          git = ProfileGit.new(directory: paths.profile, runner:)
          git.repository? && git.changes("config/configuration.yml").any?
        rescue ConfigError
          false
        end

        # The schema beside the configuration, which editors read through its
        # `$schema=./configuration.schema.json` line, is the installed gem's.
        # The profile's .gitignore keeps it out of git, so every machine keeps
        # its own copy current and an upgrade never leaves a stale one behind.
        #
        # @param dry_run [Boolean]
        # @return [void]
        def sync_schema(dry_run:)
          copy = File.join(File.dirname(path), File.basename(paths.config_schema))
          SafePath.reject_link!(copy)
          return if File.file?(copy) && File.read(copy) == File.read(paths.config_schema)

          FileUtils.cp(paths.config_schema, copy) unless dry_run
          reporter.note("#{File.basename(copy)} #{dry_run ? "would be" : "is"} updated to this release's")
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [Runner]
        attr_reader :runner

        # @return [Labels]
        attr_reader :labels

        # @return [Configuration]
        # @raise [ConfigError] with the file's name in front of what is wrong
        def read
          Configuration.load(path)
        rescue ConfigError => e
          raise ConfigError, "#{label}: #{e.message}"
        end

        # @return [void]
        # @raise [ConfigError] saying how to create or fetch the profile
        def missing!
          aside = Removal::Profile.aside(paths.profile)
          if File.directory?(aside)
            raise ConfigError, "no profile at #{labels.tilde(paths.profile)}: `dota local remove` was stopped, or is running, and has it as " \
                               "#{labels.tilde(aside)}. Run `dota local remove` again to finish, or rename that folder back to keep it"
          end

          raise ConfigError, "no profile at #{labels.tilde(paths.profile)}; " \
                             "run `dota local generate REPO` to create it as your private repository REPO, " \
                             "`dota configure` to write its configuration, then `dota install`; " \
                             "or `dota local clone REPO` to fetch the profile you already have"
        end

        # @return [void]
        # @raise [ConfigError] saying where the file is expected and how to get one
        def lost!
          raise ConfigError, "no configuration at #{label}; the profile needs config/configuration.yml: " \
                             "run `dota configure` to write one, or restore it from git"
        end

        # @return [void]
        # @raise [ConfigError]
        def unmarked!
          raise ConfigError, "#{labels.tilde(paths.profile)} is not a dot-agent profile: " \
                             "#{labels.tilde(paths.marker)} is missing or does not say #{MARKER.to_json}"
        end
      end
    end
  end
end
