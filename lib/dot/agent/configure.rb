# frozen_string_literal: true

module Dot
  module Agent
    # Writes the profile's configuration from one the gem ships, shaped
    # by the person's answers, then opens the context files (`write`), or opens it in an editor and
    # validates what was saved (`edit`). The facade of the `configure`
    # command: everything behind it is reached through these two, and `attend`, which
    # lends the way the editor is run to other commands.
    module Configure
      class << self
        # @param paths [Paths] where the profile lives
        # @param reporter [Reporter]
        # @param prompt [#select, #multi_select, #yes?, nil] asks at a terminal; nil when there is none
        # @param flow [String, nil] which configurations to start from, of {flows}, with commas between them; nil asks, or takes the complete one under -y
        # @param answers [String, nil] a YAML file of answers, or a whole configuration to use as it is
        # @param yes [Boolean] take the shipped configuration (or each saved answer), then open the editor
        # @param with [String, nil] the editor to open afterwards
        # @param dry_run [Boolean] ask and check, then print what would be written
        # @param context [Boolean, nil] open the context files afterwards; nil asks, false does not
        # @param env [Hash{String => String}] usually ENV
        # @param installer_check [#call, nil] the installer's validator, for the edit afterwards
        # @return [void]
        # @raise [UsageError] when nobody can answer and neither -y, --flow nor --answers says how to proceed
        # @raise [ConfigError] when an answer is wrong, or the configuration would not validate
        # @raise [Interrupted] on Ctrl-C in the editor
        #
        # @example
        #   Dot::Agent::Configure.write(paths:, reporter:, prompt: nil, flow: "curated")
        def write(paths:, reporter:, prompt:, flow: nil, answers: nil, yes: false, with: nil, dry_run: false, context: nil,
                  env: ENV, installer_check: nil)
          editor = ->(with:) { edit(paths:, reporter:, with:, env:, installer_check:) }
          Walk.new(paths:, reporter:, prompt:, editor:).call(flow:, answers:, yes:, with:, dry_run:)
          ContextFiles.new(paths:, reporter:, prompt:, editor: context_editor(env)).call(context:, yes:, with:, dry_run:)
        end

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

          invocation = Resolver.new(env).call(file, with:)
          if dry_run
            reporter.note("would run: #{invocation.preview}")
            return
          end

          Runner.new.call(invocation.argv)
          verdict(Validation.new(schema_path: paths.config_schema, installer_check:), file, reporter)
        end

        # Runs a program that takes over the terminal, such as a pager, and waits
        # for it, with the signals handled as they are for the editor.
        #
        # @param argv [Array<String>] the program and its arguments, never through a shell
        # @param consequence [String] ends the error when it fails
        # @return [void]
        # @raise [UsageError] when it cannot be started
        # @raise [Interrupted] when it was interrupted, or dota was told to stop
        # @raise [Error] when it exits with an error or is killed
        #
        # @example
        #   Dot::Agent::Configure.attend(["less", "-R", file], consequence: "drop --less")
        def attend(argv, consequence:) = Runner.new(consequence:).call(argv)

        # @return [Array<String>] the `--with` values, for help and messages
        def editor_names = Editors.names

        # @return [Array<String>] the `--flow` values, in the order the first question offers them
        def flows = Flows::NAMES

        private

        # @param env [Hash{String => String}]
        # @return [#call] opens one context file in the editor and waits
        def context_editor(env)
          runner = Runner.new(consequence: "what you saved in that file is kept, and not committed")
          ->(file, with:) { runner.call(Resolver.new(env).call(file, with:).argv) }
        end

        # @param validation [Validation]
        # @param file [String]
        # @param reporter [Reporter]
        # @return [void]
        # @raise [ConfigError] when the file is invalid; the file stays as edited
        # @raise [StandardError] whatever a validator raised besides that, after the verdict line
        def verdict(validation, file, reporter)
          validation.call(file)
          reporter.ok("#{file} is valid")
        rescue ConfigError
          reporter.bad("#{file} is invalid; it stays as you edited it")
          raise
        rescue StandardError => e
          reporter.bad("#{file} could not be validated (#{e.class}); it stays as you edited it")
          raise
        end

        # @param file [String]
        # @return [String]
        def missing_message(file)
          "no configuration at #{file}; run `dota configure` without --edit to write one, " \
            "or `dota local clone REPO` to fetch the profile you already have"
        end
      end
    end
  end
end
