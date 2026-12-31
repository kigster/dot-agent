# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # The blocks of the shipped configuration, in the order they are asked
      # about: each source, followed, for the bundled source, by each skill
      # the gem ships; then each executable. Nothing here is written by hand:
      # a source or executable added to the example, or a skill added to
      # `resources/skills`, is a new question on the next run.
      module Blocks
        # @return [Array<String>] the kinds of block, each a key of the answers format
        KINDS = %w[sources skills executables].freeze

        # @return [Array<String>] the keys that narrow what a source installs
        FILTERS = %w[include_skills exclude_skills include_plugins exclude_plugins].freeze

        module_function

        # @param example [Hash] configuration.example.yml, parsed
        # @param skills [Array<String>] the names of the gem's own skills
        # @return [Array<Block>]
        def from(example:, skills:)
          sources = example.fetch("sources", []).flat_map do |source|
            block = Block.new(kind: "sources", name: source.fetch("name"), filtered: FILTERS.any? { source.key?(it) })
            source["bundled"] ? [block, *skills.map { Block.new(kind: "skills", name: it, filtered: false) }] : [block]
          end
          sources + example.fetch("executables", []).map { Block.new(kind: "executables", name: it.fetch("name"), filtered: false) }
        end

        # @param directory [String] resources/skills
        # @return [Array<String>] the name of each skill in it, sorted, without {OwnSkills}, which are not a choice
        def skills_in(directory)
          (Dir.children(directory) - OwnSkills::NAMES).select { File.file?(File.join(directory, it, "SKILL.md")) }.sort
        end
      end
    end
  end
end
