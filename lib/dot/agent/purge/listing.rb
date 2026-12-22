# frozen_string_literal: true

module Dot
  module Agent
    class Purge
      # Prints everything a {Plan} would remove, by name, and what it leaves.
      class Listing
        # @param reporter [Reporter]
        # @param label [Sources::Labels]
        def initialize(reporter:, label:)
          @reporter = reporter
          @label = label
        end

        # @param plan [Plan]
        # @return [void]
        def call(plan)
          reporter.say
          reporter.say(reporter.paint("#{plan.title}: #{plan.empty? ? "nothing to remove" : "to be removed"}", 1))
          plan.entries.each { reporter.say("    #{label.tilde(it.path)}#{detail(it)}") }
          plan.plugins.each { reporter.say("    #{it.id} (marketplace plugin, removed by `#{plan.marketplace.program}`)") }
          plan.left.each { |path, reason| reporter.note("#{label.tilde(path)} stays: #{reason}") }
          plan.notes.each { reporter.note("#{plan.name}: #{it}") }
        end

        private

        # @return [Reporter]
        attr_reader :reporter

        # @return [Sources::Labels]
        attr_reader :label

        # @param entry [Entry]
        # @return [String]
        def detail(entry)
          return " -> #{Sources::Labels.printable(File.readlink(entry.path))} (only the link)" if entry.item.link?

          File.exist?(File.join(entry.path, ".git")) ? " (a git repository, with its history)" : ""
        end
      end
    end
  end
end
