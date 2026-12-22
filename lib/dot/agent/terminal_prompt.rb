# frozen_string_literal: true

require "tty-prompt"

module Dot
  module Agent
    # The prompt every question goes through: only an answer counts as one.
    # It reads through {PromptInput}, so Ctrl-D, Ctrl-Z and a closed terminal
    # raise EOFError instead of taking the default, from the moment the
    # question is on the screen until it is answered. A yes-or-no question
    # ignores the keys pressed before that, such as an Enter during a long
    # install.
    #
    # @example
    #   Dot::Agent::TerminalPrompt.new(input: $stdin, output: $stderr).yes?("Push?", default: true)
    class TerminalPrompt < ::TTY::Prompt
      # @param input [IO] a terminal
      # @param output [IO]
      def initialize(input:, output:)
        @typed = PromptInput.new(input)
        super(input: @typed, output: PromptOutput.new(output), interrupt: :signal)
      end

      # A menu.
      #
      # @return [Object] the choice, or the choices
      # @raise [EOFError] when the input ends before an answer
      def invoke_select(...) = typed.hold { super }

      # A question answered in text.
      #
      # @return [Object] the answer
      # @raise [EOFError] when the input ends before an answer
      def invoke_question(...) = typed.hold { super }

      # @return [Boolean]
      # @raise [EOFError] when the input ends before an answer
      def yes?(...) = confirming { super }

      # @return [Boolean]
      # @raise [EOFError] when the input ends before an answer
      def no?(...) = confirming { super }

      private

      # @yield asks a yes-or-no question
      # @return [Boolean] what the block returns
      def confirming
        typed.hold do
          typed.discard_typed
          yield
        end
      end

      # @return [PromptInput]
      attr_reader :typed
    end
  end
end
