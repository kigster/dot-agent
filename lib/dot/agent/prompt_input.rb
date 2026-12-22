# frozen_string_literal: true

require "delegate"
require "io/console"

module Dot
  module Agent
    # The terminal a question is read from, where the end of the input is
    # never an answer. tty-prompt takes it for one: a yes-or-no question
    # returns its default when the terminal closes, and also on Ctrl-D and
    # Ctrl-Z, which a terminal in raw mode delivers as characters; a menu waits
    # forever. Read through this, all of them raise EOFError.
    class PromptInput < SimpleDelegator
      # @return [Array<String>] the keys that end the input: Ctrl-D and Ctrl-Z
      ENDINGS = ["\x04", "\x1A"].freeze

      # @return [Integer] bytes dropped at a time
      PASTE = 4096

      # @return [String] the character typed
      # @raise [EOFError] when the input ends
      def getc(...)
        closing do
          typed = super
          raise EOFError, "the input ended" if typed.nil? || ENDINGS.include?(typed)

          typed
        end
      end

      # @yield with the terminal in raw mode
      # @return [Object] what the block returns
      # @raise [EOFError] when the terminal is closed
      def raw(...) = closing { __getobj__.raw(...) }

      # @yield with the terminal's echo off
      # @return [Object] what the block returns
      # @raise [EOFError] when the terminal is closed
      def noecho(...) = closing { __getobj__.noecho(...) }

      # Keeps the terminal in raw mode, where every key is a character for the
      # question, for as long as the block runs. tty-prompt enters it for one
      # key at a time, and a Ctrl-Z in between would suspend dota.
      #
      # @yield asks a question
      # @return [Object] what the block returns
      # @raise [EOFError] when the terminal is closed
      def hold(&) = tty? ? raw(&) : yield

      # Drops the keys pressed and not used yet: those the terminal holds, and
      # those Ruby read along with an earlier answer, as it does with a paste.
      #
      # @return [void]
      # @raise [EOFError] when the terminal is closed
      def discard_typed
        return unless tty?

        closing do
          __getobj__.iflush
          __getobj__.readpartial(PASTE) while __getobj__.wait_readable(0)
        end
      end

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
