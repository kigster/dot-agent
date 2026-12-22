# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # What a person has to know, or do, before the hooks work in an agent
      # that dota cannot settle for them.
      class Reminders
        # @param reporter [Reporter]
        # @param targets [Hash{String => Target}]
        def initialize(reporter:, targets:)
          @reporter = reporter
          @targets = targets
        end

        # @param chosen [Array<String>] the agents this run is for
        # @param changes [Array<Change>]
        # @return [void]
        def call(chosen, changes)
          has = ->(name) { changes.any? { it.path == targets[name].path && it.after } }
          reporter.note("codex: it runs a new or changed hook only after you trust it; open /hooks in Codex") if has["codex"]
          return unless chosen.include?("grok") && (has["grok"] || has["claude"])

          reporter.note("grok: in an interactive session it runs your hooks only in a folder you trust; /hooks-trust in Grok")
        end

        private

        # @return [Reporter]
        attr_reader :reporter

        # @return [Hash{String => Target}]
        attr_reader :targets
      end
    end
  end
end
