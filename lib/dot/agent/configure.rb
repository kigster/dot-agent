# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    # Opens the profile's configuration in an editor, then validates what was
    # saved. The facade of the `configure` command: everything behind it is
    # reached through `edit`.
    module Configure
      class << self
        # @param paths [Paths] where the profile lives
        # @param reporter [Reporter] progress and the verdict, on STDERR
        # @param with [String, nil] an editor name, see {Editors}; nil reads $VISUAL, then $EDITOR
        # @param dry_run [Boolean] print the command, run and validate nothing
        # @param env [Hash{String => String}] usually ENV
        # @param installer_check [#call, nil] the installer's validator, given the file;
        #   it raises ConfigError when the file is refused
        # @return [void]
        # @raise [ConfigError] when there is no configuration, or the edit leaves it invalid
        # @raise [UsageError] when no editor can be chosen or found
        # @raise [Interrupted] on Ctrl-C
        # @raise [Error] when the editor exits with an error
        #
        # @example
        #   Dot::Agent::Configure.edit(paths: Dot::Agent::Paths.default, reporter: reporter, with: "vim")
        def edit(paths:, reporter:, with: nil, dry_run: false, env: ENV, installer_check: nil)
          file = paths.config_file
          raise ConfigError, missing_message(file) unless File.file?(file)

          argv = Resolver.new(env).call(file, with:)
          if dry_run
            reporter.note("would run: #{Shellwords.join(argv)}")
            return
          end

          Runner.new.call(argv)
          verdict(Validation.new(schema_path: paths.config_schema, installer_check:), file, reporter)
        end

        private

        # @param validation [Validation]
        # @param file [String]
        # @param reporter [Reporter]
        # @return [void]
        # @raise [ConfigError] when the file is invalid; the file stays as edited
        def verdict(validation, file, reporter)
          validation.call(file)
          reporter.ok("#{file} is valid")
        rescue ConfigError
          reporter.bad("#{file} is invalid; it stays as you edited it")
          raise
        end

        # @param file [String]
        # @return [String]
        def missing_message(file)
          "no configuration at #{file}; run `dota checkout REPO` to fetch your profile " \
            "or `dota generate NAME` to create one"
        end
      end
    end
  end
end
