# frozen_string_literal: true

require "json_schemer"

module Dot
  module Agent
    class Hooks
      # The `matcher:` of a group, read by Claude Code's rule: letters, digits,
      # `_`, `-`, spaces, `,` and `|` list exact names, and anything else is a
      # JavaScript regular expression.
      #
      # @!attribute [r] text
      #   @return [String, nil] nil when the group has none
      Matcher = Data.define(:text)

      # What a matcher selects, and whether it can be one.
      class Matcher
        # @return [Array<String, nil>] the matchers that select everything
        EVERYTHING = [nil, "", "*"].freeze

        # @return [Regexp] a list of exact names
        NAMES = /\A[\w\-\s,|]+\z/

        # @return [Regexp] what the regular expressions of Rust's regex crate lack:
        #   lookahead, lookbehind and backreferences
        LOOKAROUND = /\(\?<?[=!]|\\[1-9]|\\k</

        # @return [Boolean] whether an agent can read it
        def valid?
          everything? || !pattern.nil?
        end

        # @return [Boolean]
        def lookaround? = !everything? && !names? && text.match?(LOOKAROUND)

        # @param subjects [Array<String>]
        # @return [Boolean] whether it selects any of them
        def any?(subjects)
          return true if everything?
          return subjects.intersect?(names) if names?

          subjects.any?(pattern)
        end

        # @return [String, nil] the same, a list of names separated by `|` alone, which every agent reads
        def piped = !everything? && names.any? ? names.join("|") : text

        private

        # @return [Boolean]
        def everything? = EVERYTHING.include?(text)

        # @return [Boolean]
        def names? = text.match?(NAMES)

        # @return [Array<String>] empty when it is a regular expression
        def names = names? ? text.split(/[|,]/).map(&:strip).reject(&:empty?) : []

        # @return [Regexp, nil] nil when it is not a regular expression
        def pattern
          Regexp.new(JSONSchemer::EcmaRegexp.ruby_equivalent(text))
        rescue JSONSchemer::InvalidEcmaRegexp, RegexpError
          nil
        end
      end
    end
  end
end
