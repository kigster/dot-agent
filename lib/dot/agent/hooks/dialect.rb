# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # What one agent understands of a hook, from its own documentation.
      # Translating drops the rest and says so, by name.
      #
      # A setting the agent lacks is dropped from the handler, unless the
      # handler would then do something else than it says: without its `if:` it
      # would run on every call. Such a handler is left out whole.
      #
      # @!attribute [r] events
      #   @return [Hash{String => Array<String>}] each event, and the handler types it runs
      # @!attribute [r] fields
      #   @return [Hash{String => Array<String>}] each handler type, and the keys it reads besides `type`
      # @!attribute [r] brief
      #   @return [Array<String>] events whose hooks may take at most {BRIEF} seconds
      # @!attribute [r] regexp
      #   @return [Boolean] whether every matcher is a regular expression, so a list needs `|` rather than `,`
      Dialect = Data.define(:events, :fields, :brief, :regexp) do
        # @param events [Hash{String => Array<String>}]
        # @param fields [Hash{String => Array<String>}]
        # @param brief [Array<String>]
        # @param regexp [Boolean]
        def initialize(events:, fields:, brief: [], regexp: false) = super

        # @param entries [Array<Entry>]
        # @return [Array(Array<Entry>, Array<String>)] what the agent gets, and a note for each thing it does not
        def translate(entries)
          notes = []
          kept = entries.filter_map do |entry|
            reason = refusal(entry)
            next adapt(entry, notes) unless reason

            notes << "#{entry.label}: left out, #{reason}"
            nil
          end
          [kept.uniq, notes]
        end

        private

        # @param entry [Entry]
        # @return [String, nil] why the agent cannot run it
        def refusal(entry)
          type = entry.handler["type"]
          return "it has no #{entry.event} event" unless events.key?(entry.event)
          return "it runs no #{type} hooks on #{entry.event}" unless events[entry.event].include?(type)

          lost = Dialect::ESSENTIAL.find { entry.handler.key?(it) && !fields[type].include?(it) }
          return "it has no #{lost}:" if lost

          "it runs no PowerShell hooks" if entry.handler["shell"] == "powershell" && !fields[type].include?("shell")
        end

        # @param entry [Entry]
        # @param notes [Array<String>] appended to
        # @return [Entry]
        def adapt(entry, notes)
          read = ["type", *fields[entry.handler["type"]]]
          lost = entry.handler.keys - read - Dialect::SILENT
          notes << "#{entry.label}: installed without #{lost.join(", ")}, which it does not have" if lost.any?
          handler = entry.handler.slice(*read)
          if brief.include?(entry.event) && handler.fetch("timeout", 0) > Dialect::BRIEF
            notes << "#{entry.label}: timeout cut to #{Dialect::BRIEF} seconds, the most it allows"
            handler = handler.merge("timeout" => Dialect::BRIEF)
          end
          entry.with(handler:, matcher: matcher(entry.matcher))
        end

        # @param value [String, nil]
        # @return [String, nil]
        def matcher(value)
          return value unless regexp && value&.include?(",") && value.match?(/\A[\w\-\s,|]+\z/)

          value.split(/[|,]/).map(&:strip).join("|")
        end
      end

      # The documented vocabularies.
      class Dialect
        # @return [Array<String>] keys a handler means something else without
        ESSENTIAL = %w[if args headers].freeze

        # @return [Array<String>] keys whose loss changes nothing a person would notice
        SILENT = %w[statusMessage shell commandWindows additionalContextLimit allowedEnvVars].freeze

        # @return [Integer] seconds
        BRIEF = 3

        # @param names [Array<String>]
        # @param types [Array<String>]
        # @return [Hash{String => Array<String>}]
        def self.events(names, types) = names.to_h { [it, types] }

        # @return [Array<String>] events on which Claude Code also runs prompt and agent hooks
        JUDGED = %w[PermissionDenied PostToolBatch PostToolUse PostToolUseFailure PreToolUse Stop SubagentStop TaskCompleted TaskCreated
                    TeammateIdle UserPromptExpansion UserPromptSubmit].freeze

        # https://code.claude.com/docs/en/hooks
        #
        # @return [Dialect]
        CLAUDE = new(
          events: { **events(Vocabulary::CLAUDE_EVENTS, %w[command http mcp_tool]),
            **events(JUDGED, %w[command http mcp_tool prompt agent]),
            "PermissionRequest" => %w[command http mcp_tool prompt],
            "SessionStart" => %w[command mcp_tool],
            "Setup" => %w[command] },
          fields: {
            "command" => %w[command args if timeout statusMessage async asyncRewake shell onFailure],
            "http" => %w[url headers allowedEnvVars if timeout statusMessage onFailure],
            "mcp_tool" => %w[server tool input if timeout statusMessage onFailure],
            "prompt" => %w[prompt model if timeout statusMessage],
            "agent" => %w[prompt model if timeout statusMessage]
          }
        )

        # https://learn.chatgpt.com/docs/hooks.md
        #
        # @return [Dialect]
        CODEX = new(
          events: events(Vocabulary::CODEX_EVENTS, %w[command mcp_tool]).merge("SessionEnd" => %w[command]),
          fields: { "command" => %w[command commandWindows timeout statusMessage async additionalContextLimit],
                    "mcp_tool" => %w[server tool input timeout statusMessage] },
          brief: %w[SessionEnd Interrupt], regexp: true
        )

        # https://github.com/xai-org/grok-build, user guide, chapter 10
        #
        # @return [Dialect]
        GROK = new(
          events: events(%w[SessionStart UserPromptSubmit PreToolUse PostToolUse PostToolUseFailure PermissionDenied Stop StopFailure
                            Notification SubagentStart SubagentStop PreCompact PostCompact SessionEnd], %w[command http]),
          fields: { "command" => %w[command timeout], "http" => %w[url timeout] }, regexp: true
        )

        # @return [Hash{String => Array<String>}] what the generated plugins run
        PLUGIN = { "command" => %w[command args timeout async onFailure] }.freeze

        # @return [Dialect] https://ampcode.com/manual/plugin-api
        AMP = new(fields: PLUGIN, events: events(%w[SessionStart UserPromptSubmit PreToolUse PostToolUse PostToolUseFailure Stop], %w[command]))

        # @return [Dialect] https://opencode.ai/v2/docs/build/plugins/server
        OPENCODE = new(fields: PLUGIN, events: events(%w[PreToolUse PostToolUse PostToolUseFailure], %w[command]))

        # @return [Dialect] https://docs.earendil.com/pi/latest/extensions
        PI = new(fields: PLUGIN,
                 events: events(%w[SessionStart SessionEnd UserPromptSubmit PreToolUse PostToolUse PostToolUseFailure Stop PreCompact PostCompact],
                                %w[command]))
      end
    end
  end
end
