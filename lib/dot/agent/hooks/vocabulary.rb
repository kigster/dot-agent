# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # Every word the `hooks:` section may use. configuration.schema.json
      # states the same lists, and check_spec.rb holds the two together.
      module Vocabulary
        # @return [Array<String>] the events of a tool call, the only ones an `if:` filters;
        #   on any other event Claude Code never runs a handler that has one
        TOOL_EVENTS = %w[PreToolUse PostToolUse PostToolUseFailure PermissionRequest PermissionDenied PreSkillShellCommand].freeze

        # @return [Array<String>] every event Claude Code has, https://code.claude.com/docs/en/hooks
        CLAUDE_EVENTS = (TOOL_EVENTS +
          %w[SessionStart Setup InstructionsLoaded UserPromptSubmit UserPromptExpansion MessageDisplay PostToolBatch Notification
             SubagentStart SubagentStop TaskCreated TaskCompleted Stop StopFailure Interrupt TeammateIdle ConfigChange CwdChanged
             DirectoryAdded FileChanged WorktreeCreate WorktreeRemove PreCompact PostCompact PreModelSwitch PostModelSwitch
             SessionEnd Elicitation ElicitationResult]).freeze

        # @return [Array<String>] every event Codex has, https://learn.chatgpt.com/docs/hooks.md
        CODEX_EVENTS = %w[SessionStart SessionEnd SubagentStart PreToolUse PermissionRequest PostToolUse PreModelRequest PostModelRequest
                          PreCompact PostCompact UserPromptSubmit SubagentStop Stop Interrupt].freeze

        # @return [Array<String>] every event a configuration may name
        EVENTS = (CLAUDE_EVENTS | CODEX_EVENTS).freeze

        # @return [Integer] the longest `timeout`, in seconds. A larger one is milliseconds by mistake,
        #   and agents that count in milliseconds overflow on it.
        LONGEST = 86_400

        # @return [Array<String>] keys a matcher group may carry
        GROUP_KEYS = %w[matcher hooks].freeze

        # @return [Array<String>] keys any handler may carry
        COMMON_KEYS = %w[type if timeout statusMessage].freeze

        # What each key of a handler must hold, by handler type. `script` is
        # dota's own: a program under the profile's src/hooks/, written into
        # an agent's file as the absolute path of a `command`.
        #
        # @return [Hash{String => Hash{String => Symbol}}]
        TYPES = {
          "command" => { "command" => :text, "script" => :script, "args" => :texts, "async" => :boolean, "asyncRewake" => :boolean,
                         "shell" => :shell, "onFailure" => :on_failure, "commandWindows" => :text, "additionalContextLimit" => :count },
          "http" => { "url" => :text, "headers" => :headers, "allowedEnvVars" => :texts, "onFailure" => :on_failure },
          "mcp_tool" => { "server" => :text, "tool" => :text, "input" => :mapping, "onFailure" => :on_failure },
          "prompt" => { "prompt" => :text, "model" => :text },
          "agent" => { "prompt" => :text, "model" => :text }
        }.freeze

        # @return [Hash{String => Array<String>}] the keys a handler of each type cannot do without
        REQUIRED = { "command" => [], "http" => %w[url], "mcp_tool" => %w[server tool], "prompt" => %w[prompt], "agent" => %w[prompt] }.freeze
      end
    end
  end
end
