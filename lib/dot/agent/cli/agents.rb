# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # `dota agents [list|install|update] [NAME...]`, over the
      # configuration's `agents:` block.
      class Agents < Tools
        desc "List, install or update the coding agents the configuration lists"

        example ["", "install", "install claude codex", "install claude codex --reinstall", "update", "update -n"]

        # An agent just installed gets the skills about dota itself, see {OwnSkills}.
        #
        # @param verb [String, nil]
        # @param options [Hash] as {Tools#call} takes them
        # @return [void]
        def call(verb: nil, **options)
          super
          return unless verb == "install"

          skills = OwnSkills.new(paths: paths(profile: options[:profile]), reporter:, dry_run: options.fetch(:dry_run, false))
          skills.copy
          skills.link
        end

        private

        # @return [String]
        def kind = "agents"
      end
    end
  end
end
