# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Local
        # Removes the skills and plugins dota did not install. There is no
        # --yes on purpose: a person answers for each agent, every time.
        class Purge < Command
          desc "Remove the skills and plugins dota did NOT install, agent by agent; needs --reset-my-environment"

          option :reset_my_environment, type: :boolean, default: false,
                                        desc: "Required: the only way to make dota remove or move what it did not install"
          option :backup, type: :boolean, default: false,
                          desc: "Move everything to ~/.local/share/dot-agent/purge-backup instead of deleting it, and say how to restore it"
          option :dry_run, type: :boolean, default: false, aliases: ["-n"],
                           desc: "List what would be removed, asking each agent for its plugins; needs no other flag, removes nothing"

          example ["--dry-run", "--reset-my-environment --backup", "--reset-my-environment"]

          # @param reset_my_environment [Boolean]
          # @param backup [Boolean]
          # @param profile [String, nil] a profile other than the default
          # @param dry_run [Boolean]
          # @return [void]
          def call(reset_my_environment: false, backup: false, profile: nil, dry_run: false, **)
            Dot::Agent::Purge.new(paths: paths(profile:), reporter:, prompt:).call(reset: reset_my_environment, backup:, dry_run:)
          end
        end
      end
    end
  end
end
