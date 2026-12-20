# frozen_string_literal: true

require "tty-prompt"

module Dot
  module Agent
    module CLI
      # Creates a personal profile: the private git repository whose
      # configuration `install` reads. Runs no installer.
      class Generate < Command
        desc "Create a personal profile, a private git repository that decides what install puts on this machine"

        option :directory, desc: "Create it here instead of ${XDG_CONFIG_HOME:-~/.config}/dot-agent/profile"
        option :flow, values: Generator::Questionnaire::FLOWS,
                      desc: "curated: the example as shipped; custom: ask about each part; minimal: nothing selected"
        option :answers, desc: "A YAML file of answers (flow, and each source or executables: true or false), " \
                               "or a whole configuration to use as it is"
        option :dry_run, type: :boolean, default: false, aliases: ["-n"], desc: "Ask and check everything, write nothing"
        option :yes, type: :boolean, default: false, aliases: ["-y"], desc: "Take each default instead of asking"

        example ["", "--flow minimal", "--flow custom", "--answers answers.yml --dry-run", "--directory ~/src/my-profile"]

        # @param directory [String, nil]
        # @param profile [String, nil] the same as --directory, for symmetry with every other command
        # @param options [Hash] flow, answers, dry_run, yes
        # @return [void]
        # @raise [UsageError] when both --directory and --profile are given
        def call(directory: nil, profile: nil, **options)
          raise UsageError, "--directory and --profile name the same thing; pass one" if directory && profile

          Generator.new(paths: paths(profile: directory || profile), reporter:, prompt:)
                   .call(**options.slice(:flow, :answers, :dry_run, :yes))
        end

        private

        # @return [TTY::Prompt, nil] a prompt when a person is at the terminal
        def prompt = ($stdin.tty? ? ::TTY::Prompt.new(input: $stdin, output: err, interrupt: :signal) : nil)
      end
    end
  end
end
