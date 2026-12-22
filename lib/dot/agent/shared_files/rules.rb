# frozen_string_literal: true

module Dot
  module Agent
    module SharedFiles
      # `.gitattributes`: mostly the person's, but dota adds its own rules.
      class Rules
        # @param rules [Array<String>] the lines dota adds
        def initialize(rules)
          @rules = rules
        end

        # @param before [String, nil]
        # @param after [String, nil]
        # @return [Boolean] whether nothing but rules of dota's was added
        def ours?(before, after)
          before, after = [before, after].map { it.to_s.lines(chomp: true) }
          (after - rules) == (before - rules) && (before - after).empty?
        end

        # @param _base [String]
        # @param here [String] what {#ours?} accepts, so only rules can be missing at the other side
        # @param there [String]
        # @return [String] the other side's, with the rules added here
        def merge(_base, here, there)
          there = there.lines(chomp: true)
          [*there, *((here.lines(chomp: true) & rules) - there)].map { "#{it}\n" }.join
        end

        private

        # @return [Array<String>]
        attr_reader :rules
      end
    end
  end
end
