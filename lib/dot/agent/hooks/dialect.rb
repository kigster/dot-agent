# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # What one agent understands of a hook, from its own documentation or,
      # where that is behind, its source.
      #
      # @!attribute [r] name
      #   @return [String] the agent, as a person calls it
      # @!attribute [r] events
      #   @return [Hash{String => Array<String>}] each event, and the handler types it runs
      # @!attribute [r] fields
      #   @return [Hash{String => Array<String>}] each handler type, and the keys it reads besides `type`
      # @!attribute [r] brief
      #   @return [Array<String>] events whose hooks may take at most {BRIEF} seconds
      # @!attribute [r] unguarded
      #   @return [Array<String>] events on which `onFailure: block` does nothing, or stops the hook from loading
      # @!attribute [r] subjects
      #   @return [Hash{String => Array<String>}] everything a matcher can be tested against, where that is a short list
      # @!attribute [r] piped
      #   @return [Boolean] whether a list of names must be written with `|` alone
      # @!attribute [r] lookaround
      #   @return [Symbol] `:full` when a regular expression may look ahead or behind, `:own_names` when
      #     it is then tested against the agent's own tool names alone, `:none` when it may not
      # @!attribute [r] patience
      #   @return [Integer, nil] the seconds a PreToolUse hook without a `timeout` gets, when that is far less than Claude Code's 600
      Dialect = Data.define(:name, :events, :fields, :brief, :unguarded, :subjects, :piped, :lookaround, :patience) do
        # @param name [String]
        # @param events [Hash{String => Array<String>}]
        # @param fields [Hash{String => Array<String>}]
        # @param brief [Array<String>]
        # @param unguarded [Array<String>]
        # @param subjects [Hash{String => Array<String>}]
        # @param piped [Boolean]
        # @param lookaround [Symbol]
        # @param patience [Integer, nil]
        def initialize(name:, events:, fields:, brief: [], unguarded: [], subjects: {}, piped: false, lookaround: :full, patience: nil) = super

        # @param entries [Array<Entry>]
        # @return [Array(Array<Entry>, Array<String>)] what the agent gets, and a note for each thing it does not
        def translate(entries) = Translation.new(self).call(entries)

        # @param entries [Array<Entry>] ones the agent reads from another agent's file
        # @return [Array<String>] a note for each thing it does not do with them
        def overheard(entries) = Translation.new(self).overheard(entries)
      end

      # The documented vocabularies.
      class Dialect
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
          name: "Claude Code",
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

        # https://learn.chatgpt.com/docs/hooks.md, and for `onFailure`, which
        # it does not mention, the source of 0.173.0 to 0.179.0:
        # codex-rs/protocol/src/hooks.rs and codex-rs/hooks/src/engine. Where
        # `block` cannot be kept, Codex skips the whole hook, or ignores it on Interrupt.
        #
        # @return [Dialect]
        CODEX = new(
          name: "Codex",
          events: events(Vocabulary::CODEX_EVENTS, %w[command mcp_tool]).merge("SessionEnd" => %w[command]),
          fields: { "command" => %w[command commandWindows timeout statusMessage async additionalContextLimit onFailure],
                    "mcp_tool" => %w[server tool input timeout statusMessage onFailure] },
          brief: %w[SessionEnd Interrupt], unguarded: %w[SessionEnd Interrupt PreModelRequest PostModelRequest], piped: true, lookaround: :none
        )

        # @return [Array<String>] every event of Claude Code's that Grok has too
        GROK_EVENTS = %w[SessionStart UserPromptSubmit PreToolUse PostToolUse PostToolUseFailure PermissionDenied Stop StopFailure
                         Notification SubagentStart SubagentStop PreCompact PostCompact SessionEnd].freeze

        # The guide Grok 1.0.112 installs, ~/.grok/docs/user-guide/10-hooks.md,
        # which is newer than the one in https://github.com/xai-org/grok-build
        #
        # @return [Dialect]
        GROK = new(
          name: "Grok",
          events: events(GROK_EVENTS, %w[command http]),
          fields: { "command" => %w[command args timeout onFailure], "http" => %w[url timeout onFailure] },
          unguarded: GROK_EVENTS - %w[PreToolUse UserPromptSubmit], subjects: { "SessionStart" => %w[new load] },
          piped: true, lookaround: :own_names, patience: 5
        )

        # @return [Hash{String => Array<String>}] what the generated plugins run
        PLUGIN = { "command" => %w[command args timeout async onFailure] }.freeze

        # @return [Dialect] https://ampcode.com/manual/plugin-api
        AMP = new(name: "Amp", fields: PLUGIN, unguarded: %w[SessionStart Stop], subjects: { "SessionStart" => %w[startup] },
                  events: events(%w[SessionStart UserPromptSubmit PreToolUse PostToolUse PostToolUseFailure Stop], %w[command]))

        # @return [Dialect] https://opencode.ai/v2/docs/build/plugins/server
        OPENCODE = new(name: "opencode", fields: PLUGIN, events: events(%w[PreToolUse PostToolUse PostToolUseFailure], %w[command]))

        # @return [Dialect] https://docs.earendil.com/pi/latest/extensions
        PI = new(name: "Pi", fields: PLUGIN, unguarded: %w[SessionStart SessionEnd Stop PostCompact],
                 events: events(%w[SessionStart SessionEnd UserPromptSubmit PreToolUse PostToolUse PostToolUseFailure Stop PreCompact PostCompact],
                                %w[command]))
      end
    end
  end
end
