# frozen_string_literal: true

module Dot
  module Agent
    class Gather
      # What the {Finder} found, and what it left out and why.
      #
      # @!attribute [r] candidates
      #   @return [Array<Candidate>]
      # @!attribute [r] installed
      #   @return [Array<String>] the names dota installed
      # @!attribute [r] refused
      #   @return [Hash{String => String}] path => why it cannot be copied, though somebody may want it
      # @!attribute [r] passed_over
      #   @return [Hash{String => String}] path => why it is not for gathering
      Findings = Data.define(:candidates, :installed, :refused, :passed_over) do
        # @return [Array<String>] every skill that is known by name, taken or refused
        def skill_names = candidates.select { it.kind == :skills }.map(&:name) + refused.keys.map { File.basename(it) }

        # @param names [Array<String>]
        # @return [Findings] nothing but the skills of those names
        def only_skills(names)
          with(candidates: candidates.select { it.kind == :skills && names.include?(it.name) }, installed: [],
               refused: refused.select { |path, _| names.include?(File.basename(path)) }, passed_over: {})
        end
      end
    end
  end
end
