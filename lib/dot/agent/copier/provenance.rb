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
      # longer has it. One it found already as it would have copied it is moved
      # to ~/.agents/.backups instead. An edited one is reported and left, and an item that
      # was there before dot-agent recorded anything is never touched.
      class Provenance
        # @param paths [Paths]
        # @return [Provenance] this machine's record
        # @raise [ConfigError] when the record is not one dota wrote
        def self.load(paths)
          new(agents: paths.agents, record: InstallRecord.load(paths), pending: Pending.new(Pending.path(paths)))
        end

        # @param agents [String] the ~/.agents directory
        # @param record [InstallRecord]
        # @param pending [Pending]
        def initialize(agents:, record:, pending:)
          @agents = agents
          @store = record
          @pending = pending
          adopt_finished
        end

        # @return [InstallRecord] what is recorded, and what a killed run had finished copying
        attr_reader :store

        # Noted before the copy is made, so that it is known as dota's even if
        # the run is killed before {#record}.
        #
        # @param label [String]
        # @param target [String]
        # @param fingerprint [String] what target is about to hold
        # @return [void]
        def intend(label, target, fingerprint) = pending.add(place(label, target).delete_prefix("#{agents}/"), fingerprint)

        # @param label [String] "skills" or "plugins"
        # @param target [String] the copy just made under ~/.agents/label
        # @param adopted [Boolean] whether it was found there instead, see {InstallRecord#adopted?}
        # @return [Array<InstallRecord::Row>, nil] nil when the record cannot hold it, see {InstallRecord#add}
        def record(label, target, adopted: false) = store.add(place(label, target), adopted:)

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
        # @param target [String] ~/.agents/label/name
        # @return [Boolean] whether it was there before, so that it may be the only copy of somebody's work
        def adopted?(label, target) = store.adopted?(place(label, target))

        # @param label [String]
        # @param name [String]
        # @return [void]
        def forget(label, name) = store.forget(File.join(agents, label, name))

        # @return [void]
        def save
          store.save
          pending.clear
        end

        private

        # @return [String]
        attr_reader :agents

        # @return [Pending]
        attr_reader :pending

        # Records what a killed run had finished copying: exactly what it was
        # about to write, and nothing the comparison does not see.
        #
        # @return [void]
        def adopt_finished
          pending.items.each do |name, fingerprint|
            path = File.join(agents, name)
            store.add(path) if SafePath.plain_tree?(path) && SafePath.content_fingerprint(path) == fingerprint
          end
        end

        # @param label [String]
        # @param target [String]
        # @return [String] AGENTS.md itself, or the item of a folder
        def place(label, target) = label == INSTRUCTIONS ? File.join(agents, label) : File.join(agents, label, File.basename(target))
      end
    end
  end
end
