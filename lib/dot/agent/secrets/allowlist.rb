# frozen_string_literal: true

module Dot
  module Agent
    class Secrets
      # What a rule matches and is no secret: placeholders, words, the names of
      # variables.
      class Allowlist
        # @param data [Hash{String => Object}] `regexes`, what they are held against (`regexTarget`), and `stopwords`
        def initialize(data)
          @target = data["regexTarget"]
          @expressions = data.fetch("regexes", []).map { Rule.expression(it) }
          @stopwords = data.fetch("stopwords", []).map(&:downcase)
        end

        # @param value [String] what may be a secret
        # @param match [MatchData]
        # @param text [String] what was searched
        # @return [Boolean] whether it is none
        def allows?(value, match, text)
          subject = { "match" => -> { match[0] }, "line" => -> { line(match, text) } }.fetch(target, -> { value }).call
          expressions.any? { it.match?(subject) } || word?(value.downcase(:ascii))
        end

        private

        # @return [String, nil]
        attr_reader :target

        # @return [Array<Regexp>]
        attr_reader :expressions

        # @return [Array<String>]
        attr_reader :stopwords

        # @param value [String]
        # @return [Boolean]
        def word?(value) = stopwords.any? { value.include?(it) }

        # @param match [MatchData]
        # @param text [String]
        # @return [String] the whole line the match starts on
        def line(match, text)
          first = match.begin(0).zero? ? 0 : (text.rindex("\n", match.begin(0) - 1) || -1) + 1
          text[first...(text.index("\n", match.begin(0)) || text.size)]
        end
      end
    end
  end
end
