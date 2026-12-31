# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # `dota agents [list|install|update] [NAME...]`, over the
      # configuration's `agents:` block.
      class Agents < Tools
        desc "List, install or update the coding agents the configuration lists"

        example ["", "install", "install claude codex", "install claude codex --reinstall", "update", "update -n"]

        # An agent just installed gets the skills about dota itself, see
        # {OwnSkills}, whether or not the installer of another one failed.
        #
        # @param verb [String, nil]
        # @param options [Hash] as {Tools#call} takes them
        # @return [void]
        # @raise [Sources::InstallerFailed] once the skills are in, when an installer failed
        def call(verb: nil, **)
          super
          teach(**) if verb == "install"
        rescue Sources::InstallerFailed
          teach(**) if verb == "install"
          raise
        end

        private

        # @param names [Array<String>, nil] the agents asked for; none means all
        # @param dry_run [Boolean]
        # @param profile [String, nil]
        # @return [void]
        # @raise [Error] when an agent's folder could not be written
        def teach(names: [], dry_run: false, profile: nil, **)
          paths = paths(profile:)
          skills = OwnSkills.new(paths:, reporter:, dry_run:, owners: Sources.new(paths:, reporter:).assembled.owners)
          skills.copy
          skills.link
          not_yet(AgentHomes.new(paths), Array(names))
          skills.finish!
        end

        # An agent makes its folder when it first runs, so one asked for by name may have none yet.
        #
        # @param homes [AgentHomes]
        # @param names [Array<String>]
        # @return [void]
        def not_yet(homes, names)
          names.filter_map { homes.named(it) }.reject { File.directory?(it.root) }.each do |home|
            reporter.note("#{home.name} has no #{home.root} yet: start it once, then run `dota install` to give it the skills about dota")
          end
        end

        # @return [String]
        def kind = "agents"
      end
    end
  end
end
