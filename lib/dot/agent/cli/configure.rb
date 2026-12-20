# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # Opens the profile's configuration in an editor, then validates it.
      class Configure < Command
        desc "Open the profile's configuration in your editor, then validate it"

        option :with, type: :string, desc: "Editor to use: #{Dot::Agent::Configure.editor_names.join(", ")}; " \
                                           "default $VISUAL, then $EDITOR"
        option :dry_run, type: :boolean, default: false, aliases: ["-n"],
                         desc: "Print the command that would run; run and validate nothing"

        example ["--with vscode", "--with vim", "-n"]

        # @param with [String, nil] an editor name
        # @param dry_run [Boolean]
        # @param profile [String, nil] a profile other than the default
        # @return [void]
        # @raise [ConfigError] when there is no valid profile, or the edit leaves the configuration invalid
        # @raise [UsageError] when no editor can be chosen or found
        def call(with: nil, dry_run: false, profile: nil, **)
          paths = paths(profile:)
          Dot::Agent::Sources.new(paths:, reporter:).ready!
          Dot::Agent::Configure.edit(paths:, reporter:, with:, dry_run:,
                                     installer_check: Dot::Agent::Sources.method(:validate_file))
        end
      end
    end
  end
end
