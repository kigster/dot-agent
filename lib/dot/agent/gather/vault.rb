# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Gather
      # `src/vendor` in the profile, where gathered copies go.
      class Vault
        # @return [String] relative to the profile
        FOLDER = "src/vendor"

        # @param kind [Symbol] :skills or :plugins
        # @return [String] relative to the profile
        def self.folder(kind) = "#{FOLDER}/#{kind}"

        # @param item [Candidate, Inventory::Row]
        # @return [String] where it goes, relative to the profile
        def self.relative(item) = "#{folder(item.kind)}/#{item.vendor.name}/#{item.name}"

        # @param profile [String]
        def initialize(profile:)
          @profile = profile
        end

        # @return [Array<String>] the folders of plugins, whose skills belong to the plugin
        PLUGINS = ["src/plugins", folder(:plugins)].freeze

        # @return [Integer] how many folders below src/ a skill may be
        DEPTH = 8

        # Looks in all of src/, since two skills of one name cannot both be
        # installed, whichever source each is in.
        #
        # @param item [Candidate]
        # @return [String, nil] the profile's skill or plugin of that name
        def existing(item) = present(item.kind).find { File.basename(it).casecmp?(item.name) }

        # @return [Array<String>] the vendors that have plugins here
        def plugin_vendors = present(:plugins).filter_map { it[%r{/#{FOLDER}/plugins/([^/]+)/[^/]+\z}, 1] }.uniq

        # @return [Boolean] whether any skill has been gathered
        def skills? = outermost(Vault.folder(:skills)).any?

        # @param row [Inventory::Row]
        # @return [void]
        # @raise [ConfigError] when a folder on the way is a link
        # @raise [Error] when it cannot be copied, something is there, or the original changed since it was listed
        def store(row)
          to = SafePath.child!(profile, Vault.relative(row))
          raise Error, "#{to} appeared while gathering; nothing was written over it" if File.exist?(to)

          Copier::Tree.copy(row.real, to)
          return if SafePath.content_fingerprint(to) == row.sha256

          FileUtils.rm_rf(to)
          raise Error, "#{row.path} changed while it was being copied; run it again"
        end

        private

        # @return [String]
        attr_reader :profile

        # @param kind [Symbol]
        # @return [Array<String>] absolute paths
        def present(kind)
          return outermost("src").map { File.join(profile, it) } if kind == :skills

          Dir.glob(["src/plugins/*/", "#{Vault.folder(:plugins)}/*/*/"], base: profile).sort.map { File.join(profile, it.chomp("/")) }
        end

        # What `install` finds: a SKILL.md inside a skill is one of its files,
        # not a skill of its own.
        #
        # @param folder [String] relative to the profile
        # @param depth [Integer]
        # @return [Array<String>] the skills in it, relative to the profile
        def outermost(folder, depth = DEPTH)
          path = File.join(profile, folder)
          return [] if depth.zero? || PLUGINS.include?(folder) || !File.directory?(path)
          return [folder] if AgentHomes::Shape.skill?(path)

          Dir.children(path).reject { it.start_with?(".") }.sort.flat_map { outermost("#{folder}/#{it}", depth - 1) }
        end
      end
    end
  end
end
