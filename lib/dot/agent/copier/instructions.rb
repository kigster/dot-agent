# frozen_string_literal: true

module Dot
  module Agent
    class Copier
      # The AGENTS.md row: the gem's generic instructions followed by the
      # profile's own, installed as one file.
      #
      # The composition is deterministic so that a dry run and a real run, and
      # two machines with one profile, write the same bytes. A profile section
      # whose heading matches a generic one replaces it, and {#overrides} names
      # each, so the replacement is reported rather than silent.
      #
      # @!attribute [r] generic
      #   @return [String] the gem's resources/config/AGENTS.md
      # @!attribute [r] additions
      #   @return [String] the profile's config/AGENTS.md, which may be absent
      Instructions = Data.define(:generic, :additions) do
        # @return [String] the name under ~/.agents
        def label = INSTRUCTIONS

        # @return [Symbol] the {Selection} part it belongs to
        def part = :agents_md

        # @return [Boolean] never: the gem ships the generic half
        def generated? = false

        # @return [Boolean] whether the generic instructions are there to install
        def present? = File.file?(generic)

        # @return [Boolean] never: it is one file
        def directory? = false

        # @return [Array<String>] none: a file has no items
        def items = []

        # @return [String] where it comes from, for the line that reports the copy
        def origin = File.file?(additions) ? "#{generic} + #{additions}" : generic

        # @return [String] the generic text with the profile's appended
        def text = composition.first

        # @return [Array<String>] the generic headings the profile replaced
        def overrides = composition.last

        private

        # @return [Array(String, Array<String>)]
        def composition
          base = File.read(generic)
          return [base, []] unless File.file?(additions)

          Sections.merge(base, File.read(additions))
        end
      end
    end
  end
end
