# frozen_string_literal: true

module Dot
  module Agent
    class AgentHomes
      # One entry of a {Place}: a skill, a plugin, or a link to one or to a
      # folder of them.
      #
      # @!attribute [r] path
      #   @return [String] absolute; the link itself, not what it leads to
      # @!attribute [r] name
      #   @return [String] relative to its place: `tidy`, or `category/tidy`
      # @!attribute [r] place
      #   @return [Place]
      Item = Data.define(:path, :name, :place) do
        # @return [Boolean]
        def link? = File.symlink?(path)

        # @return [Symbol] :skills or :plugins; a folder in skills/ with a manifest and no SKILL.md is a plugin
        def kind = place.shape == Shape::SKILL && !Shape.skill?(path) && Shape.manifest?(path) ? :plugins : place.kind

        # @return [Array<Item>] itself, or, for a link to a folder of skills, each skill in there
        def units = Shape.match?(place.shape, path) ? [self] : place.search(path, name)
      end
    end
  end
end
