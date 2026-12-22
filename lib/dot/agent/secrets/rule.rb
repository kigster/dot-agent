# frozen_string_literal: true

module Dot
  module Agent
    class Secrets
      # One rule: an expression, the words without which it is not worth
      # trying, how random the value must look, and what is no secret after all.
      class Rule
        # @return [Integer] seconds one expression may take on one part of a file
        TIMEOUT = 5

        # gitleaks is written in Go, whose expressions differ from Ruby's in
        # two spellings that its rules use, and Ruby warns on the terminal about a third.
        #
        # @param source [String]
        # @return [Regexp] for binary text
        def self.expression(source) = Regexp.new(source.gsub("(?s:", "(?m:").gsub("(?P<", "(?<").gsub("[^]]+]", "[^\\]]+\\]"), timeout: TIMEOUT)

        # @param data [Hash{String => Object}]
        # @param shared [Allowlist] applied as well as the rule's own
        def initialize(data, shared:)
          @id = data.fetch("id")
          @what = data.fetch("description").sub(/\A(?:Detected|Uncovered|Discovered|Identified|Found|Recognized)\s+/i, "").split(/[,.;] /).first.chomp(".")
          @expression = Rule.expression(data.fetch("regex"))
          @keywords = data.fetch("keywords", [])
          @path = Rule.expression(data["path"]) if data["path"]
          @group = data["secretGroup"]
          @entropy = data["entropy"]
          @allowlists = [shared, *data.fetch("allowlists", []).map { Allowlist.new(it) }]
        end

        # @return [String]
        attr_reader :id

        # @return [String] what it finds, for a sentence
        attr_reader :what

        # @param lower [String] the text in lower case
        # @param file [String]
        # @return [Boolean] whether it can match at all
        def applies?(lower, file) = (path.nil? || path.match?(file)) && (keywords.empty? || keywords.any? { lower.include?(it) })

        # @param text [String] binary
        # @return [Array<Integer>] the byte each secret starts at
        # @raise [Regexp::TimeoutError]
        def matches(text)
          found = []
          at = 0
          while (match = expression.match(text, at))
            number = group || (1...match.size).find { match[it] && !match[it].empty? } || 0
            found << match.begin(number) if secret?(match[number], match, text)
            at = [match.end(0), match.begin(0) + 1].max
            break if at > text.bytesize
          end
          found
        end

        private

        # @return [Regexp]
        attr_reader :expression

        # @return [Array<String>] in lower case
        attr_reader :keywords

        # @return [Regexp, nil] the only paths it is for
        attr_reader :path

        # @return [Integer, nil] the group that holds the secret; nil for the first that matched
        attr_reader :group

        # @return [Float, nil]
        attr_reader :entropy

        # @return [Array<Allowlist>]
        attr_reader :allowlists

        # @param value [String]
        # @param match [MatchData]
        # @param text [String]
        # @return [Boolean]
        def secret?(value, match, text)
          return false if entropy && randomness(value) <= entropy

          allowlists.none? { it.allows?(value, match, text) }
        end

        # Shannon's entropy, in bits for each character.
        #
        # @param value [String]
        # @return [Float]
        def randomness(value)
          value.each_char.tally.values.sum(0.0) { |count| (count.to_f / value.size).then { |share| -share * Math.log2(share) } }
        end
      end
    end
  end
end
