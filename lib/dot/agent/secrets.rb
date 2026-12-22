# frozen_string_literal: true

module Dot
  module Agent
    # Finds what looks like a secret in files that are about to enter a git
    # repository. The rules are those of gitleaks (MIT), copied in
    # vendor/gitleaks, and a few of dota's own for what gitleaks leaves to a
    # person: passwords too plain to stand out, and values without quotes.
    #
    # It says where, and what kind. The value itself is never returned, so no
    # caller can print it.
    #
    # @example
    #   Dot::Agent::Secrets.new(rules_file: paths.secret_rules).scan("config.rb")
    #   #=> [#<data Finding line=3, what="a GitHub Personal Access Token">]
    class Secrets
      # Something suspicious in a file.
      #
      # @!attribute [r] line
      #   @return [Integer, nil] counted from 1; nil when it is about the file as a whole
      # @!attribute [r] what
      #   @return [String]
      Finding = Data.define(:line, :what)

      # File names that mean a secret, whatever is inside.
      #
      # @return [Hash{Regexp => String}]
      NAMES = {
        /\A\.env(?!rc\z|\.(?:example|sample|template)\z)/i => "an environment file",
        /\.(?:pem|key|p12|pfx|jks|keystore)\z/i => "a key file",
        /\Aid_(?:rsa|dsa|ecdsa|ed25519)\z/ => "an SSH key",
        /\A(?:\.netrc|\.pypirc|credentials)\z/i => "a credentials file"
      }.freeze

      # @return [Integer] how much of a file is looked at at a time
      WINDOW = 4 * 1024 * 1024

      # @return [Integer] how much of it is looked at again with the next part, so nothing hides on the border
      OVERLAP = 64 * 1024

      # @param rules_file [String] the vendored rules
      def initialize(rules_file:)
        @rules = Rules.load(rules_file)
      end

      # Reads all of the file, however large it is.
      #
      # @param file [String]
      # @param content [IO, StringIO, nil] what to read instead, for a file that is not on disk like that
      # @return [Array<Finding>] one for each suspicious line; empty when there is none
      def scan(file, content = nil)
        named = NAMES.find { |pattern, _| File.basename(file).match?(pattern) }
        return [Finding.new(line: nil, what: named.last)] if named

        windows(file, content).flat_map { |text, first_line| findings(text, first_line, file) }.uniq(&:line).sort_by { it.line.to_i }
      rescue Regexp::TimeoutError
        [Finding.new(line: nil, what: "something that could not be checked in reasonable time")]
      rescue SystemCallError
        [Finding.new(line: nil, what: "something that could not be read")]
      end

      private

      # @return [Rules]
      attr_reader :rules

      # @param file [String]
      # @param content [IO, StringIO, nil]
      # @return [Enumerator<Array(String, Integer)>] the parts of the file, each with the number of its first line
      def windows(file, content)
        Enumerator.new { |parts| content ? split(content, parts) : File.open(file, "rb") { split(it, parts) } }
      end

      # @param io [IO, StringIO]
      # @param parts [Enumerator::Yielder]
      # @return [void]
      def split(io, parts)
        line = 1
        text = io.read(WINDOW).to_s
        until text.empty?
          parts << [text, line]
          more = io.read(WINDOW) or break
          line += text.byteslice(0, [text.bytesize - OVERLAP, 0].max).count("\n")
          text = text.byteslice([text.bytesize - OVERLAP, 0].max..) + more
        end
      end

      # @param text [String]
      # @param first_line [Integer]
      # @param file [String]
      # @return [Array<Finding>]
      def findings(text, first_line, file)
        rules.matches(text, file).map { |offset, what| Finding.new(line: first_line + text.byteslice(0, offset).count("\n"), what:) }
      end
    end
  end
end
