# frozen_string_literal: true

require "date"
require "fileutils"

module Dot
  module Agent
    class Linker
      # Moves a real file out of the way under its {BackupName}: dated, and
      # never on top of a backup that is already there.
      class Backup
        # @param context [Context]
        # @param today [Date] injectable so the name is predictable in specs
        def initialize(context, today: Date.today)
          @context = context
          @today = today
        end

        # @param target [String] the real file to move aside
        # @param label [String] how the report names it
        # @return [String] the path it was (or under dry run would be) saved as
        def call(target, label)
          saved = BackupName.free(target, today:)
          FileUtils.mv(target, saved) unless context.dry_run
          context.reporter.warn("#{label} was a real file, saved as #{File.basename(saved)}")
          saved
        end

        private

        # @return [Context]
        attr_reader :context
        # @return [Date]
        attr_reader :today
      end
    end
  end
end
