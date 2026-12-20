# frozen_string_literal: true

require "tty-prompt"

module Dot
  module Agent
    module CLI
      # Creates a personal profile: the private git repository whose
      # configuration `install` reads. Runs no installer. With a NAME it also
      # commits the profile and publishes it as a private repository.
      class Generate < Command
        desc "Create a personal profile, a private git repository that decides what install puts on this machine; " \
             "with NAME, also publish it as a private repository"

        argument :name, desc: "Publish as this private GitHub repository, NAME or OWNER/NAME, through the gh CLI"
        argument :remote, desc: "Push to this git address instead of creating a GitHub repository (needs NAME)"

        option :directory, desc: "Create it here instead of ${XDG_CONFIG_HOME:-~/.config}/dot-agent/profile"
        option :flow, values: Generator::Questionnaire::FLOWS,
                      desc: "curated: the example as shipped; custom: ask about each part; minimal: nothing selected"
        option :answers, desc: "A YAML file of answers (flow, and each source or executables: true or false), " \
                               "or a whole configuration to use as it is"
        option :dry_run, type: :boolean, default: false, aliases: ["-n"], desc: "Ask and check the flow, NAME and REMOTE; write nothing, commit nothing, call neither gh nor the network"
        option :yes, type: :boolean, default: false, aliases: ["-y"], desc: "Take each default instead of asking"

        example ["", "--flow minimal", "--flow custom", "--answers answers.yml --dry-run", "--directory ~/src/my-profile",
                 "my-dot-agent-config", "my-dot-agent-config -y", "my-dot-agent-config --dry-run",
                 "my-dot-agent-config git@git.example.com:alan/my-dot-agent-config.git"]

        # @param name [String, nil] the repository to publish as; nil keeps the profile local
        # @param remote [String, nil] an address to push to instead of GitHub
        # @param directory [String, nil]
        # @param profile [String, nil] the same as --directory, for symmetry with every other command
        # @param options [Hash] flow, answers, dry_run, yes
        # @return [void]
        # @raise [UsageError] when both --directory and --profile are given, or a remote has no NAME
        def call(name: nil, remote: nil, directory: nil, profile: nil, **options)
          raise UsageError, "--directory and --profile name the same thing; pass one" if directory && profile

          paths = paths(profile: directory || profile)
          generator = Generator.new(paths:, reporter:, prompt:)
          generate = ->(**extra) { generator.call(**options.slice(:flow, :answers, :dry_run, :yes), **extra) }
          return generate.call unless name || remote

          Publish.call(name:, remote:, paths:, reporter:, prompt:, **options.slice(:dry_run, :yes)) { generate.call(announce: false) }
        end

        private

        # @return [TTY::Prompt, nil] a prompt when a person is at the terminal
        def prompt = ($stdin.tty? ? ::TTY::Prompt.new(input: $stdin, output: err, interrupt: :signal) : nil)
      end
    end
  end
end
