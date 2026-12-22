# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Local
        # Creates a personal profile, the private git repository whose
        # configuration `install` reads, and publishes it to REPO. It writes no
        # configuration and asks nothing: `dota configure` comes next.
        class Generate < Command
          desc "Create your profile, a private git repository, and publish it to REPO; `dota configure` comes next"

          argument :repo, required: false,
                          desc: "NAME or OWNER/NAME (default: dot-agent-${USER}), created as a private GitHub repository through gh; " \
                                "or the address of an existing empty repository to push to (a path starts with /, ./, ../ or ~)"
          argument :directory, desc: "Create the profile here instead of ${XDG_CONFIG_HOME:-~/.config}/dot-agent/profile"

          option :dry_run, type: :boolean, default: false, aliases: ["-n"],
                           desc: "Say what would be created, committed and pushed; touch nothing, call neither gh nor the network"

          example ["", "my-dot-agent-config", "alan-turing/my-dot-agent-config", "my-dot-agent-config --dry-run",
                   "git@git.example.com:alan/my-dot-agent-config.git", "my-dot-agent-config ~/src/my-profile"]

          # @param repo [String, nil] where to publish; nil for the default name
          # @param directory [String, nil] where to create the profile
          # @param profile [String, nil] the same as DIRECTORY, for symmetry with every other command
          # @param dry_run [Boolean]
          # @return [void]
          # @raise [UsageError] when both DIRECTORY and --profile are given, or REPO is wrong
          def call(repo: nil, directory: nil, profile: nil, dry_run: false, **)
            raise UsageError, "DIRECTORY and --profile name the same thing; pass one" if directory && profile

            paths = paths(profile: directory || profile)
            generator = Generator.new(paths:, reporter:)
            Publish.call(repo: repo || Publish.default_repo, paths:, reporter:, dry_run:) { generator.call(dry_run:) }
          end
        end
      end
    end
  end
end
