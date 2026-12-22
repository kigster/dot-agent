# frozen_string_literal: true

module Dot
  module Agent
    class AgentHomes
      # One folder where people put skills or plugins.
      #
      # @!attribute [r] directory
      #   @return [String] absolute
      # @!attribute [r] root
      #   @return [String] the agent's folder it is in
      # @!attribute [r] home
      #   @return [String] the home directory
      # @!attribute [r] kind
      #   @return [Symbol] :skills or :plugins
      # @!attribute [r] shape
      #   @return [Symbol] what counts as one of them, see {Shape}
      # @!attribute [r] label
      #   @return [String] what it is called in a backup; no two places of one agent share it
      # @!attribute [r] depth
      #   @return [Integer] how many folders down the agent looks
      # @!attribute [r] reserved
      #   @return [Array<String>] names in it that are the agent's
      Place = Data.define(:directory, :root, :home, :kind, :shape, :label, :depth, :reserved) do
        # What people put here: hidden names, the agent's own and anything that
        # is not a skill or a plugin are left out. A link is one item when
        # something in what it leads to counts.
        #
        # @return [Array<Item>] sorted by name
        def items = names.flat_map { find(File.join(directory, it), it, depth, [File.realpath(directory)]) }

        # What is here and in no {#items} entry, for a report: folders that
        # hold no skill or plugin, and links that lead nowhere.
        #
        # @return [Array<String>] absolute paths
        def strays
          found = items.map { it.name.split("/").first }
          (names - found).map { File.join(directory, it) }
                         .select { File.directory?(it) || (File.symlink?(it) && !File.exist?(it)) }
        end

        # @param path [String] a folder a link leads to
        # @param name [String] put in front of the name of what is found in it
        # @return [Array<Item>] the skills in it
        def search(path, name) = within(path, name, depth, [])

        # @return [String, nil] the symbolic link on the way here, the folder itself included: below the
        #   home directory, or from the agent's folder down when that is outside it
        def link_on_the_way
          top = directory.start_with?("#{home}/") ? home : File.dirname(root)
          steps = directory.delete_prefix("#{top}/").split("/")
          steps.each_index.map { File.join(top, *steps[0..it]) }.find { File.symlink?(it) }
        end

        private

        # @return [Array<String>] the visible names here that are not the agent's
        def names
          return [] unless File.directory?(directory)

          Dir.children(directory).reject { |name| name.start_with?(".") || reserved.any? { it.casecmp?(name) } }.sort
        end

        # @param path [String]
        # @param name [String]
        # @param levels [Integer] how many levels, this one included, may be looked at
        # @param chain [Array<String>] the real folders on the way here, so a link back to one ends the search
        # @return [Array<Item>]
        def find(path, name, levels, chain)
          item = Item.new(path:, name:, place: self)
          return [item] if Shape.match?(shape, path)
          return [] if shape != Shape::SKILL || levels <= 1 || !File.directory?(path) || chain.include?(File.realpath(path))

          inside = within(path, name, levels - 1, chain)
          inside.any? && File.symlink?(path) ? [item] : inside
        end

        # @param path [String] a folder
        # @param name [String]
        # @param levels [Integer]
        # @param chain [Array<String>]
        # @return [Array<Item>]
        def within(path, name, levels, chain)
          Dir.children(path).reject { it.start_with?(".") || it == "node_modules" }.sort
             .flat_map { find(File.join(path, it), "#{name}/#{it}", levels, [*chain, File.realpath(path)]) }
        end
      end
    end
  end
end
