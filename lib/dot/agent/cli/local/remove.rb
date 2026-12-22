# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Local
        # Takes what dota installed off this machine, the local profile last.
        class Remove < Command
          desc "Remove what dota installed on this machine, its links, its hooks and the local profile; keeps what you edited"

          option :yes, type: :boolean, default: false, aliases: ["-y"], desc: "Remove without asking"
          option :dry_run, type: :boolean, default: false, aliases: ["-n"], desc: "List what would be removed; remove nothing"

          example ["--dry-run", "", "--yes"]

          # @param profile [String, nil] a profile other than the default
          # @param yes [Boolean]
          # @param dry_run [Boolean]
          # @return [void]
          def call(profile: nil, yes: false, dry_run: false, **)
            Removal.new(paths: paths(profile:), reporter:, prompt:).call(yes:, dry_run:)
          end
        end
      end
    end
  end
end
