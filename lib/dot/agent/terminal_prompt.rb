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

      # @return [Integer] rows of a list's screen that hold no entry: the question
      #   with its instructions, wrapped on a narrow terminal, and the cursor's own
      AROUND = 5

      # @return [Integer] columns before an entry's text (the marker and the box), and one after it
      BESIDE = 5

      # A list to mark several entries in, never larger than the terminal: a
      # list that scrolls is drawn again below itself at each key. An entry takes
      # one row, cut where it is too long. What was picked is said afterwards, by
      # name, instead of above the list while it grows.
      #
      # @param question [String]
      # @param menu [Hash{String => Object}, Array<String>] `name: purpose` => what picking it returns
      # @param per_page [Integer] the most entries to show at once
      # @param default [Array<Integer>] the entries marked at first, from 1; the cursor starts on the first of them
      # @return [Array<Object>] in the order of the menu
      # @raise [EOFError] when the input ends before an answer
      def multi_select(question, menu, per_page: menu.size, default: [], **)
        menu = menu.to_h { [it, it] } unless menu.is_a?(Hash)
        rows, columns = ::TTY::Screen.size
        picked = super(question, menu.transform_keys { cut(it, columns - BESIDE) }, echo: false, show_help: :always,
                                                                                    per_page: per_page.clamp(1, [rows - AROUND, 1].max),
                                                                                    default: default.rotate, **)
        chosen = menu.select { |_, value| picked.include?(value) }
        typed.hold { say("  #{chosen.empty? ? "none" : chosen.keys.map { it.split(": ").first }.join(", ")}") }
        chosen.values
      end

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

      # @param text [String]
      # @param room [Integer] columns
      # @return [String]
      def cut(text, room) = text.length > room ? "#{text[0, room - 1]}…" : text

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
