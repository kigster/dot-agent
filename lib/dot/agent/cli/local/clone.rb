# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Local
        # Clones the private profile repository into the profile directory.
        # Runs no installer.
        class Clone < Command
          desc "Clone your private profile repository into the profile directory"

          argument :repo, required: true, desc: "Anything git clone accepts: an SSH or HTTPS URL, or a path"
          option :dry_run, type: :boolean, default: false, aliases: ["-n"],
                           desc: "Check the destination and say what would be cloned; no network, nothing written"

          example ["git@github.com:you/my-agent-profile", "https://github.com/you/my-agent-profile --dry-run",
                   "git@github.com:you/my-agent-profile --profile ~/src/me"]

          # @param repo [String] the repository to clone
          # @param profile [String, nil] the destination, instead of the default profile directory
          # @param dry_run [Boolean]
          # @return [void]
          def call(repo:, profile: nil, dry_run: false, **)
            Dot::Agent::Checkout.call(repo:, paths: paths(profile:), reporter:, dry_run:)
          end
        end
      end
    end
  end
end
