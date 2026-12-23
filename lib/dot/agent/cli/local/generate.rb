# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Local
        # Creates a personal profile, the private git repository whose
        # configuration `install` reads, and publishes it to REPO. It writes no
        # configuration: `dota configure` comes next. It asks before it pushes to
        # a repository that exists.
        class Generate < Command
          desc "Create your profile, a private git repository, and publish it to REPO; `dota configure` comes next"

          argument :repo, required: false,
                          desc: "NAME or OWNER/NAME on GitHub (default: dot-agent-${USER}), created private through gh when it is missing; " \
                                "or an address, created the same way when it is on github.com and missing. You are asked before anything goes to one that exists (a path starts with /, ./, ../ or ~)"
          argument :directory, desc: "Create the profile here instead of ${XDG_CONFIG_HOME:-~/.config}/dot-agent/profile"

          option :dry_run, type: :boolean, default: false, aliases: ["-n"],
                           desc: "Say what would be created, committed and pushed; touch nothing. Asks gh who you are only when git config github.user does not say"

          option :yes, type: :boolean, default: false, aliases: ["-y"],
                       desc: "Push to a blank repository, or clone the profile it holds, without asking; an overwrite is always asked about"

          example ["", "my-dot-agent-config", "alan-turing/my-dot-agent-config", "my-dot-agent-config --dry-run",
                   "git@git.example.com:alan/my-dot-agent-config.git", "my-dot-agent-config ~/src/my-profile"]

          # @param repo [String, nil] where to publish; nil for the default name
          # @param directory [String, nil] where to create the profile
          # @param profile [String, nil] the same as DIRECTORY, for symmetry with every other command
          # @param dry_run [Boolean]
          # @param yes [Boolean]
          # @return [void]
          # @raise [UsageError] when both DIRECTORY and --profile are given, or REPO is wrong
          def call(repo: nil, directory: nil, profile: nil, dry_run: false, yes: false, **)
            raise UsageError, "DIRECTORY and --profile name the same thing; pass one" if directory && profile

            paths = paths(profile: directory || profile)
            generator = Generator.new(paths:, reporter:)
            Publish.call(repo: repo || Publish.default_repo, paths:, reporter:, prompt:, yes:, dry_run:) { generator.call(dry_run:) }
          end
        end
      end
    end
  end
end
