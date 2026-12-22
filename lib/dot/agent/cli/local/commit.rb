# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Local
        # Commits the profile's changes, once `dota config validate` would pass.
        class Commit < Command
          desc "Check the profile's configuration, then commit every change in the profile"

          option :message, type: :string, default: ProfileGit::MESSAGE, aliases: ["-m"], desc: "The commit message"
          option :dry_run, type: :boolean, default: false, aliases: ["-n"], desc: "Check, and list what would be committed; commit nothing"

          example ["", "-m \"Add a skill\"", "--dry-run"]

          # @param message [String]
          # @param profile [String, nil] a profile other than the default
          # @param dry_run [Boolean]
          # @return [void]
          def call(message: ProfileGit::MESSAGE, profile: nil, dry_run: false, **)
            Dot::Agent::Local.commit(paths: paths(profile:), reporter:, message:, dry_run:)
          end
        end
      end
    end
  end
end
