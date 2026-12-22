# frozen_string_literal: true

require "tty-prompt"

module Dot
  module Agent
    # The prompt every question goes through: only an answer counts as one.
    # It reads through {PromptInput}, so Ctrl-D, Ctrl-Z and a closed terminal
    # raise EOFError instead of taking the default, and a yes-or-no question
    # ignores the keys pressed before it was on the screen, such as an Enter
    # during a long install.
    #
    # @example
    #   Dot::Agent::TerminalPrompt.new(input: $stdin, output: $stderr).yes?("Push?", default: true)
    class TerminalPrompt < ::TTY::Prompt
      # @param input [IO] a terminal
      # @param output [IO]
      def initialize(input:, output:)
        @typed = PromptInput.new(input)
        super(input: @typed, output:, interrupt: :signal)
      end

      # @return [Boolean]
      # @raise [EOFError] when the input ends before an answer
      def yes?(...)
        typed.discard_typed
        super
      end

      private

      # @return [PromptInput]
      attr_reader :typed
    end
  end
end
