# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Local
        # Pushes the profile to `origin`.
        class Push < Command
          desc "Push the profile's commits to origin"

          option :dry_run, type: :boolean, default: false, aliases: ["-n"], desc: "Say what would be pushed; no network"

          example ["", "--dry-run"]

          # @param profile [String, nil] a profile other than the default
          # @param dry_run [Boolean]
          # @return [void]
          def call(profile: nil, dry_run: false, **)
            Dot::Agent::Local.push(paths: paths(profile:), reporter:, dry_run:)
          end
        end
      end
    end
  end
end
