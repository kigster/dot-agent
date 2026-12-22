# frozen_string_literal: true

require "delegate"
require "stringio"

module Dot
  module Agent
    # The screen a question is drawn on. {TerminalPrompt} keeps the terminal in
    # raw mode while it asks, and there a line feed moves down without
    # returning to the first column, so a terminal is given both.
    class PromptOutput < SimpleDelegator
      # @param texts [Array<Object>]
      # @return [Integer]
      def write(*texts)
        text = texts.join
        __getobj__.write(tty? ? text.gsub(/(?<!\r)\n/, "\r\n") : text)
      end

      # @param texts [Array<Object>]
      # @return [nil]
      def print(*texts)
        write(*texts)
        nil
      end

      # @param lines [Array<Object>] as IO#puts takes them
      # @return [nil]
      def puts(*lines)
        write(StringIO.new(String.new(encoding: Encoding::UTF_8)).tap { it.puts(*lines) }.string)
        nil
      end

      # @param text [Object]
      # @return [self]
      def <<(text)
        write(text)
        self
      end
    end
  end
end
