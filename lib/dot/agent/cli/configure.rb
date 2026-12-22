# frozen_string_literal: true

require "tty-prompt"

module Dot
  module Agent
    module CLI
      # Writes the profile's configuration from one the gem ships, asking
      # which, and for a manual selection about each block; or, with --edit, opens it in an editor and
      # validates it. Then opens the context files, and commits only those
      # the person wrote in.
      class Configure < Command
        desc "Write the profile's configuration from one the gem ships, or block by block; --edit opens it in your editor instead"

        option :flow, values: Dot::Agent::Configure.flows,
                      desc: "The configuration to start from (asked at a terminal). minimal: nothing; " \
                            "curated: everything dot-agent ships; manual: ask about each block of it"
        option :answers, desc: "A YAML file of answers (flow, sources, skills, executables, agents), " \
                               "or a whole configuration to use as it is"
        option :yes, type: :boolean, default: false, aliases: ["-y"],
                     desc: "Take the shipped configuration (with --flow manual, each saved answer) and open it in the editor"
        option :edit, type: :boolean, default: false, desc: "Ask nothing: open the configuration in the editor, then validate it"
        option :with, type: :string, desc: "Editor to use: #{Dot::Agent::Configure.editor_names.join(", ")}; " \
                                           "default $VISUAL, then $EDITOR"
        option :context, type: :boolean, desc: "Open your context files in the editor afterwards, and commit the ones you write in " \
                                               "(asked at a terminal; -y opens them)"
        option :dry_run, type: :boolean, default: false, aliases: ["-n"],
                         desc: "Ask and check, then print the configuration; write nothing. With --edit, print the editor command"

        example ["", "-y", "--flow ruby", "--flow minimal", "--answers answers.yml --dry-run", "--edit --with vscode", "--edit -n"]

        # @param options [Hash] the flags above, and --profile
        # @return [void]
        # @raise [ConfigError] when there is no profile, an answer is wrong, or the configuration is invalid
        # @raise [UsageError] when no editor can be found, or nobody can answer
        def call(**options)
          paths = paths(profile: options[:profile])
          sources = Dot::Agent::Sources.new(paths:, reporter:)
          check = Dot::Agent::Sources.method(:validate_file)
          return edit(paths:, sources:, check:, **options) if options[:edit]

          sources.profile!
          Dot::Agent::Configure.write(paths:, reporter:, prompt:, installer_check: check,
                                      **options.slice(:flow, :answers, :yes, :with, :dry_run, :context))
        end

        private

        # @param paths [Paths]
        # @param sources [Sources]
        # @param check [#call]
        # @param options [Hash]
        # @return [void]
        # @raise [UsageError] when --edit is combined with a flag of the walk
        def edit(paths:, sources:, check:, **options)
          walk = options.values_at(:flow, :answers).any? || options[:yes]
          raise UsageError, "--edit opens the configuration alone; drop --context, or drop --edit" if options[:context]
          raise UsageError, "--edit asks nothing; drop --flow, --answers and -y, or drop --edit" if walk

          sources.ready!
          Dot::Agent::Configure.edit(paths:, reporter:, with: options[:with], dry_run: options[:dry_run], installer_check: check)
        end

        # @return [TTY::Prompt, nil] a prompt when a person is at the terminal
        def prompt = ($stdin.tty? ? ::TTY::Prompt.new(input: $stdin, output: err, interrupt: :signal) : nil)
      end
    end
  end
end
