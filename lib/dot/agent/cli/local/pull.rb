# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Local
        # Brings the profile up to date with `origin`.
        class Pull < Command
          desc "Bring the profile up to date with origin; stops for changes of yours"

          option :dry_run, type: :boolean, default: false, aliases: ["-n"], desc: "Say what would be pulled; no network, nothing written"

          example ["", "--dry-run"]

          # @param profile [String, nil] a profile other than the default
          # @param dry_run [Boolean]
          # @return [void]
          def call(profile: nil, dry_run: false, **)
            Dot::Agent::Local.pull(paths: paths(profile:), reporter:, dry_run:)
          end
        end
      end
    end
  end
end
