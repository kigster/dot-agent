# frozen_string_literal: true

require "delegate"

module Dot
  module Agent
    # The terminal a question is read from. tty-prompt does not notice that
    # its input has closed: a menu waits forever, and a yes-or-no question
    # takes its default, so `install` would commit and push with nobody there
    # to agree. Read through this, a closed terminal raises EOFError.
    class PromptInput < SimpleDelegator
      # @return [String] the character typed
      # @raise [EOFError] when the terminal is closed
      def getc(...) = closing { super || raise(EOFError, "the terminal is closed") }

      # @yield with the terminal in raw mode
      # @return [Object] what the block returns
      # @raise [EOFError] when the terminal is closed
      def raw(...) = closing { __getobj__.raw(...) }

      # @yield with the terminal's echo off
      # @return [Object] what the block returns
      # @raise [EOFError] when the terminal is closed
      def noecho(...) = closing { __getobj__.noecho(...) }

      private

      # Linux answers EIO, not an end of file, for a terminal that hung up.
      #
      # @yield the operation on the terminal
      # @return [Object] what the block returns
      # @raise [EOFError]
      def closing
        yield
      rescue Errno::EIO
        raise EOFError, "the terminal is closed"
      end
    end
  end
end
