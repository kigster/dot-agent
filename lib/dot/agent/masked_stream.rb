# frozen_string_literal: true

require "delegate"
require "stringio"

module Dot
  module Agent
    # An output stream that masks the password of every URL written to it. In
    # all else it is the stream it wraps (`tty?`, `winsize`, `fileno`), so
    # colours, prompts and progress lines work as they would without it.
    #
    # Each write is masked by itself, so a URL has to arrive in one piece, as
    # it does from everything that prints whole messages or lines.
    #
    # @example
    #   MaskedStream.new($stderr).puts("https://alan:secret@host/x") # prints https://***@host/x
    class MaskedStream < SimpleDelegator
      # @param stream [IO]
      # @param addresses [Array<String>] addresses to mask wherever they are quoted, however they are typed
      def initialize(stream, addresses: [])
        super(stream)
        @addresses = addresses
      end

      # @param texts [Array<Object>]
      # @return [Integer] how many bytes it was given
      def write(*texts)
        text = texts.join
        __getobj__.write(Checkout.redact(text, address: addresses))
        text.bytesize
      end

      # @param text [String]
      # @return [Integer]
      def syswrite(text) = write(text)

      # @param text [String]
      # @return [Integer]
      def write_nonblock(text, **) = write(text)

      # @param text [Object]
      # @return [self]
      def <<(text)
        write(text)
        self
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

      # @param template [String]
      # @param values [Array<Object>]
      # @return [nil]
      def printf(template, *values)
        write(format(template, *values))
        nil
      end

      private

      # @return [Array<String>]
      attr_reader :addresses
    end
  end
end
