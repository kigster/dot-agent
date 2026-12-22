# frozen_string_literal: true

module Dot
  module Agent
    # The progress lines every step prints: one glyph, one message, on STDERR,
    # so STDOUT stays free for anything a user might pipe.
    class Reporter
      # @param err [IO] where the lines go
      # @param color [Boolean] whether to colour the glyphs
      def initialize(err: $stderr, color: err.tty? && !ENV.key?("NO_COLOR"))
        @err = err
        @color = color
        @failures = 0
      end

      # @return [Integer] how many ✗ lines were printed. In an install or a refresh each one fails the run
      attr_reader :failures

      # @param msg [String]
      # @return [void]
      def say(msg = "") = err.puts(msg)

      # @param msg [String] something that worked
      # @return [void]
      def ok(msg) = say("  #{paint("✓", 32)} #{msg}")

      # @param msg [String] something worth knowing, nothing done
      # @return [void]
      def note(msg) = say("  #{paint("·", 2)} #{msg}")

      # @param msg [String] something odd, the run goes on
      # @return [void]
      def warn(msg) = say("  #{paint("!", 33)} #{msg}")

      # @param msg [String] something that failed
      # @return [void]
      def bad(msg)
        @failures += 1
        say("  #{paint("✗", 31)} #{msg}")
      end

      # @param text [String]
      # @param code [Integer, String] the ANSI SGR code, `"1;33"` for bold yellow
      # @return [String] text, coloured when colour is on
      def paint(text, code) = color ? "\e[#{code}m#{text}\e[0m" : text.to_s

      # @return [Boolean]
      attr_reader :color

      private

      # @return [IO]
      attr_reader :err
    end
  end
end
