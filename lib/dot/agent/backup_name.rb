# frozen_string_literal: true

require "date"

module Dot
  module Agent
    # The dated name a file is saved aside under before something replaces it,
    # shared by the copy and the link steps so every backup reads the same:
    # `<file>.backup.on.<YYYY-MM-DD>`, then `-2`, `-3` ... when that is taken.
    # ISO order, so the backups of one file sort by date, and never on top of
    # a backup already there: a second run in one day must not destroy what
    # the first one saved.
    #
    # @example
    #   Dot::Agent::BackupName.free("/home/alan/AGENTS.md") #=> "/home/alan/AGENTS.md.backup.on.2026-12-15"
    module BackupName
      module_function

      # @param target [String] the file about to be moved aside
      # @param today [Date] injectable so the name is predictable in specs
      # @return [String] the first free name for it
      def free(target, today: Date.today)
        base = "#{target}.backup.on.#{today.iso8601}"
        Enumerator.produce(1) { it + 1 }.lazy
                  .map { it == 1 ? base : "#{base}-#{it}" }
                  .find { !File.exist?(it) && !File.symlink?(it) }
      end

      # @param target [String]
      # @return [Array<String>] the backups of it that are there, sorted by name
      def taken(target)
        folder, name = File.split(target)
        return [] unless File.directory?(folder)

        Dir.children(folder).grep(/\A#{Regexp.escape(name)}\.backup\.on\.\d{4}-\d\d-\d\d(-\d+)?\z/).sort.map { File.join(folder, it) }
      end
    end
  end
end
