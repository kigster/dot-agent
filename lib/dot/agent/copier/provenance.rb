# frozen_string_literal: true

module Dot
  module Agent
    class Copier
      # The copy step's view of the {InstallRecord}: what it put into
      # ~/.agents (AGENTS.md and each item of skills, plugins, context and
      # bin), and whether each is still as it was put there.
      #
      # It is what lets a profile take a skill away. The sources build prunes
      # the work directory, but ~/.agents holds copies, and a copy nobody
      # recorded may be somebody's own. So only an item this installer copied,
      # still exactly as it copied it, is removed when the work directory no
      # longer has it. An edited one is reported and left, and an item that
      # was there before dot-agent recorded anything is never touched.
      class Provenance
        # @param paths [Paths]
        # @return [Provenance] this machine's record
        # @raise [ConfigError] when the record is not one dota wrote
        def self.load(paths) = new(agents: paths.agents, record: InstallRecord.load(paths))

        # @param agents [String] the ~/.agents directory
        # @param record [InstallRecord]
        def initialize(agents:, record:)
          @agents = agents
          @store = record
        end

        # @param label [String] "skills" or "plugins"
        # @param target [String] the copy just made under ~/.agents/label
        # @return [Array<InstallRecord::Row>, nil] nil when the record cannot hold it, see {InstallRecord#add}
        def record(label, target) = store.add(place(label, target))

        # @param label [String]
        # @return [void]
        def clear(label) = store.forget(File.join(agents, label))

        # @param label [String]
        # @param wanted [Array<String>] the names the work directory has now
        # @return [Array<String>] names recorded under `label` that it no longer has, sorted
        def retired(label, wanted) = store.names_under(File.join(agents, label)) - wanted

        # @param label [String]
        # @param target [String] ~/.agents/label/name
        # @return [Boolean] whether it is still exactly what this installer
        #   copied; never for an item it has no record of
        def unchanged?(label, target) = store.unchanged?(place(label, target))

        # @param label [String]
        # @param name [String]
        # @return [void]
        def forget(label, name) = store.forget(File.join(agents, label, name))

        # @return [void]
        def save = store.save

        private

        # @return [String]
        attr_reader :agents

        # @return [InstallRecord]
        attr_reader :store

        # @param label [String]
        # @param target [String]
        # @return [String] AGENTS.md itself, or the item of a folder
        def place(label, target) = label == INSTRUCTIONS ? File.join(agents, label) : File.join(agents, label, File.basename(target))
      end
    end
  end
end
