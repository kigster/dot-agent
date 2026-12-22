# frozen_string_literal: true

module Dot
  module Agent
    class FileManifest
      # The files of installed items that the profile's git ignores, a
      # `.DS_Store` in `src/skills/tidy` for one. No other machine gets them,
      # so a list for all machines leaves them out.
      class Ignored
        # @param paths [Paths]
        # @param assembly [Sources::Assembly]
        def initialize(paths:, assembly:)
          @paths = paths
          @assembly = assembly
        end

        # @param entries [Array<Copier::Entry, Copier::Bundle, Copier::Instructions>]
        # @return [Array<String>] the paths of the ignored files in them, spelled as in {Row#path}
        def in(entries)
          entries.select { it.present? && it.directory? }.flat_map do |entry|
            # A source that failed can leave a link that leads nowhere.
            entry.items.select { File.exist?(it) }.flat_map { of("#{entry.label}/#{File.basename(it)}", it) }
          end
        end

        private

        # @param key [String] `skills/tidy`, its place under ~/.agents
        # @param item [String] where the copy step reads it from
        # @return [Array<String>]
        def of(key, item)
          home = home_of(key, item)
          return [] unless home

          ignored.filter_map { ".agents/#{key}#{it.delete_prefix(home)}" if it == home || it.start_with?("#{home}/") }
        end

        # @return [Paths]
        attr_reader :paths

        # @return [Sources::Assembly]
        attr_reader :assembly

        # @return [Array<String>] relative to the profile; none when git cannot tell
        def ignored
          @ignored ||= begin
            git = ProfileGit.new(directory: paths.profile)
            git.repository? ? git.read("ls-files", "-z", "--others", "--ignored", "--exclude-standard").split("\0") : []
          rescue ConfigError
            []
          end
        end

        # A skill in the work directory is a link into the profile, and a
        # plugin a copy, whose skills are links into that copy.
        #
        # @param key [String]
        # @param item [String]
        # @return [String, nil] its place in the profile, relative to it; nil when it comes from elsewhere
        def home_of(key, item)
          real = File.realpath(item)
          return relative(real, paths.profile) if relative(real, paths.profile)

          source = assembly.source_of(key)
          inside = relative(real, paths.plugins)
          return unless source&.local && inside

          name, *rest = inside.split("/")
          File.join(*[source.local, source.path, (name unless source.type == "plugin"), *rest].compact)
        end

        # @param real [String]
        # @param directory [String]
        # @return [String, nil]
        def relative(real, directory)
          top = File.exist?(directory) && "#{File.realpath(directory)}/"
          real.delete_prefix(top) if top && real.start_with?(top)
        end
      end
    end
  end
end
