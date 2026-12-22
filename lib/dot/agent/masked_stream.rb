# frozen_string_literal: true

require "delegate"
require "stringio"

module Dot
  module Agent
    # An output stream that masks the password of every URL written to it, except
    # through {#write_verbatim}. In
    # all else it is the stream it wraps (`tty?`, `winsize`, `fileno`), so
    # colours, prompts and progress lines work as they would without it.
    #
    # Each write is masked by itself, so a URL has to arrive in one piece, as
    # it does from everything that prints whole messages or lines.
    #
    # @example
    #   MaskedStream.new($stderr).puts("https://alan:secret@host/x") # prints https://***@host/x
    class MaskedStream < SimpleDelegator
      # What it does not offer, though the stream it wraps does: `putc` writes
      # one character at a time and `pwrite` past the stream's buffer, so
      # neither shows a URL whole.
      #
      # @return [Array<Symbol>]
      WITHHELD = %i[putc pwrite].freeze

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

      # Writes bytes as they are. In a PDF a run of compressed bytes can look
      # like the password of a URL, and masking it would break the file. Only
      # for a document the gem itself ships: nothing here is masked.
      #
      # @param bytes [String]
      # @return [Integer] how many bytes were written
      def write_verbatim(bytes) = __getobj__.binmode.write(bytes)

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

      # @param name [Symbol]
      # @return [Object] what the wrapped stream answers
      # @raise [NoMethodError] for what is {WITHHELD}
      def method_missing(name, ...)
        raise NoMethodError, "#{self.class} does not offer #{name}, which would print unmasked" if WITHHELD.include?(name)

        super
      end

      # @param name [Symbol]
      # @param include_private [Boolean]
      # @return [Boolean]
      def respond_to_missing?(name, include_private) = !WITHHELD.include?(name) && super

      private

      # @return [Array<String>]
      attr_reader :addresses
    end
  end
end
