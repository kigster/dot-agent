# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # Carries out planned changes, keeping the record a step ahead of the files.
      class Changes
        # @param record [Record]
        # @param reporter [Reporter]
        # @param dry_run [Boolean]
        def initialize(record:, reporter:, dry_run:)
          @record = record
          @reporter = reporter
          @dry_run = dry_run
        end

        # @param changes [Array<Change>]
        # @return [void]
        def apply(changes)
          reporter.note("dry run: nothing written") if dry_run
          changes.each do |change|
            perform(change) unless dry_run
            change.lines.each { |kind, line| reporter.public_send(kind, line) }
          end
        end

        private

        # @return [Record]
        attr_reader :record

        # @return [Reporter]
        attr_reader :reporter

        # @return [Boolean]
        attr_reader :dry_run

        # @param change [Change]
        # @return [void]
        def perform(change)
          if change.write
            record.put(change.path, change.during)
            change.write.call
          end
          record.put(change.path, change.after)
        end
      end
    end
  end
end
