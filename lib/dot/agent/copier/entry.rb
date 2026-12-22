# frozen_string_literal: true

module Dot
  module Agent
    class Copier
      # One row of the copy table: a single file or directory, installed under
      # ~/.agents by its label. The label is also the name it lands as, which is
      # what keeps the tree Linker walks the shape it expects.
      #
      # @!attribute [r] label
      #   @return [String] the name under ~/.agents, and what is reported
      # @!attribute [r] source
      #   @return [String] the file or directory copied from
      # @!attribute [r] generated
      #   @return [Boolean] whether the sources build makes it, rather than the gem shipping it
      # @!attribute [r] part
      #   @return [Symbol] the {Selection} part it belongs to, {Selection::CORE} when no selector names it
      Entry = Data.define(:label, :source, :generated, :part) do
        # @param label [String]
        # @param source [String]
        # @param generated [Boolean]
        # @param part [Symbol]
        def initialize(label:, source:, generated: false, part: Selection::CORE) = super

        # @return [Boolean] whether the sources build makes it
        def generated? = generated

        # @return [Boolean] whether there is anything to copy
        def present? = File.exist?(source)

        # @return [Boolean] whether it is a set of independent items rather than one file
        def directory? = File.directory?(source)

        # The independent items inside, each of which may already be installed
        # on its own: a skill, a command, a bundle. A name dota was working
        # under when a run was killed is none of them.
        #
        # @return [Array<String>] absolute paths, sorted
        def items = (Dir.children(source) - [".gitkeep"]).grep_v(Leftovers::NAME).sort.map { File.join(source, it) }

        # @return [String] where it comes from, for the line that reports the copy
        def origin = source
      end
    end
  end
end
