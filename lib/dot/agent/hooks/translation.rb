# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # Puts entries into one agent's {Dialect}, with a note for everything
      # that gets lost on the way. A guard that is missing, or that lets a
      # call through, must never be a surprise.
      class Translation
        # @return [Array<String>] keys a handler means something else without
        ESSENTIAL = %w[if args headers].freeze

        # @return [Array<String>] keys whose loss changes nothing a person would notice
        SILENT = %w[statusMessage shell commandWindows additionalContextLimit allowedEnvVars].freeze

        # @return [Hash{String => String}] what goes on when a hook that should have blocked it fails
        CONSEQUENCES = Hash.new("goes on").merge("PreToolUse" => "lets the call through", "PermissionRequest" => "lets the call through",
                                                 "UserPromptSubmit" => "lets the prompt through").freeze

        # @param dialect [Dialect]
        def initialize(dialect)
          @dialect = dialect
        end

        # @param entries [Array<Entry>]
        # @return [Array(Array<Entry>, Array<String>)] what the agent gets, and a note for each thing it does not
        def call(entries)
          notes = []
          kept = entries.filter_map do |entry|
            reason = refusal(entry, ESSENTIAL)
            next adapt(entry, notes) unless reason

            notes << "#{entry.label}: left out, #{reason}"
            nil
          end
          [kept.uniq, notes + impatience(kept)]
        end

        # For entries the agent reads from another agent's file, as they are.
        #
        # @param entries [Array<Entry>]
        # @return [Array<String>] a note for each thing the agent does not do with them
        def overheard(entries)
          run, skipped = entries.partition { refusal(it, %w[if]).nil? }
          notes = skipped.map { "#{it.label}: skipped by #{dialect.name}, #{refusal(it, %w[if])}" }
          run.each { notes.concat(losses(it, "run by #{dialect.name}")) }
          notes + impatience(run)
        end

        private

        # @return [Dialect]
        attr_reader :dialect

        # @param entry [Entry]
        # @param essential [Array<String>] keys it must not lose
        # @return [String, nil] why the agent does not run it
        def refusal(entry, essential)
          type = entry.handler["type"]
          return "it has no #{entry.event} event" unless dialect.events.key?(entry.event)
          return "it runs no #{type} hooks on #{entry.event}" unless dialect.events[entry.event].include?(type)

          lost = essential.find { entry.handler.key?(it) && !reads(entry).include?(it) }
          return "it has no #{lost}:" if lost
          return "it runs no PowerShell hooks" if entry.handler["shell"] == "powershell" && !reads(entry).include?("shell")

          mismatch(entry)
        end

        # @param entry [Entry]
        # @return [String, nil] why its matcher never selects anything there
        def mismatch(entry)
          matcher = Matcher.new(entry.matcher)
          return "its regular expressions have no lookahead, lookbehind or backreferences" if matcher.lookaround? && dialect.lookaround == :none

          subjects = dialect.subjects[entry.event]
          "its #{entry.event} is only ever #{subjects.join(" or ")}" unless subjects.nil? || matcher.any?(subjects)
        end

        # @param entry [Entry]
        # @param notes [Array<String>] appended to
        # @return [Entry]
        def adapt(entry, notes)
          notes.concat(losses(entry, "installed"))
          handler = entry.handler.slice("type", *reads(entry))
          handler = handler.except("onFailure") if unheld(entry)
          if dialect.brief.include?(entry.event) && handler.fetch("timeout", 0) > Dialect::BRIEF
            notes << "#{entry.label}: timeout cut to #{Dialect::BRIEF} seconds, the most it allows"
            handler = handler.merge("timeout" => Dialect::BRIEF)
          end
          entry.with(handler:, matcher: dialect.piped ? Matcher.new(entry.matcher).piped : entry.matcher)
        end

        # @param entry [Entry]
        # @param verb [String] what happens to it all the same
        # @return [Array<String>]
        def losses(entry, verb)
          lost = entry.handler.keys - ["type", "onFailure", *reads(entry)] - SILENT
          notes = []
          notes << "#{entry.label}: #{verb} without #{lost.join(", ")}, which #{dialect.name} does not have" if lost.any?
          notes << "#{entry.label}: #{verb}, but its onFailure: block does nothing: #{unheld(entry)}" if unheld(entry)
          notes << "#{entry.label}: #{dialect.name} tests this matcher against its own tool names alone, never Claude Code's" if own_names?(entry)
          notes
        end

        # @param entry [Entry]
        # @return [Boolean]
        def own_names?(entry)
          dialect.lookaround == :own_names && Vocabulary::TOOL_EVENTS.include?(entry.event) && Matcher.new(entry.matcher).lookaround?
        end

        # @param entry [Entry]
        # @return [String, nil] what happens when the hook fails, if the agent does not hold to `onFailure: block`
        def unheld(entry)
          return unless entry.handler["onFailure"] == "block"
          return "a hook that runs in the background (async) blocks nothing" if entry.handler["async"] && reads(entry).include?("async")
          return if reads(entry).include?("onFailure") && !dialect.unguarded.include?(entry.event)

          "if this hook crashes or times out, #{dialect.name} #{CONSEQUENCES[entry.event]}"
        end

        # @param entries [Array<Entry>]
        # @return [Array<String>] a note on the guards that may run out of time where Claude Code would wait
        def impatience(entries)
          hasty = entries.select { it.event == "PreToolUse" && !it.handler.key?("timeout") && it.handler["onFailure"] != "block" }
          return [] if dialect.patience.nil? || hasty.empty?

          ["#{hasty.map(&:label).uniq.join(", ")}: no timeout: is set, so #{dialect.name} waits #{dialect.patience} seconds and then lets the call through"]
        end

        # @param entry [Entry]
        # @return [Array<String>] the keys the agent reads on such a handler
        def reads(entry) = dialect.fields[entry.handler["type"]]
      end
    end
  end
end
