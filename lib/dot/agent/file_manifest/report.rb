# frozen_string_literal: true

module Dot
  module Agent
    class FileManifest
      # What a person should know after a copy: a skill the manifest did not
      # list, updates that are waiting, and what is installed here and is not
      # what the manifest lists.
      class Report
        # @param manifest [FileManifest] as it was
        # @param paths [Paths]
        # @param assembly [Sources::Assembly]
        # @param reporter [Reporter]
        # @param ignored [Array<String>] the paths the manifest leaves out
        def initialize(manifest:, paths:, assembly:, reporter:, ignored:)
          @manifest = manifest
          @paths = paths
          @assembly = assembly
          @reporter = reporter
          @ignored = ignored
        end

        # @param rows [Array<Row>] the manifest as it will be
        # @param outcomes [Hash{String => Symbol}] as {Copier::Placer#outcomes}
        # @return [void]
        def call(rows, outcomes)
          unlisted(outcomes)
          waiting(outcomes.values.count(:outdated))
          different(rows.group_by(&:item), outcomes.select { |_, outcome| [:same, *Copier::Placer::SKIPPED].include?(outcome) }.keys)
        end

        private

        # @return [FileManifest]
        attr_reader :manifest

        # @return [Paths]
        attr_reader :paths

        # @return [Sources::Assembly]
        attr_reader :assembly

        # @return [Reporter]
        attr_reader :reporter

        # @return [Array<String>]
        attr_reader :ignored

        # A part with no rows at all has not been installed before, and then everything in it is new.
        #
        # @param outcomes [Hash{String => Symbol}]
        # @return [void]
        def unlisted(outcomes)
          items = manifest.rows.map(&:item).uniq
          labels = manifest.rows.map(&:label).uniq
          outcomes.each do |key, outcome|
            source = assembly.owners[key]
            next if source.nil? || items.include?(key) || !labels.include?(key.split("/").first)

            doing = Listing::WRITTEN.include?(outcome) ? "installed all the same, and added" : "it is already here, and is added"
            reporter.warn(reporter.paint("#{key} from #{source} is not in the file manifest: #{doing}", "1;33"))
          end
        end

        # @param count [Integer]
        # @return [void]
        def waiting(count)
          return if count.zero?

          reporter.note("#{count} installed #{count == 1 ? "skill or plugin has an update" : "skills and plugins have updates"} waiting: run `dota refresh`")
        end

        # @param wanted [Hash{String => Array<Row>}] by item
        # @param keys [Array<String>] the items this run left as they were
        # @return [void]
        def different(wanted, keys)
          own, skills = keys.select { wanted.key?(it) && differs?(it, wanted[it]) }.partition { gem?(it) }
          if skills.any?
            reporter.warn("already installed, and not what the file manifest lists: #{skills.join(", ")}. `dota refresh` updates what nobody " \
                          "edited; `dota install --overwrite` replaces the rest too, saving it first")
          end
          return if own.empty?

          reporter.note("not what the file manifest lists: #{own.join(", ")}. Another machine has another version of dot-agent, or of your profile")
        end

        # @param key [String]
        # @return [Boolean] whether it comes with the gem or the profile, where `refresh` changes nothing
        def gem?(key) = !assembly.owners.key?(key) || assembly.source_of(key)&.bundled

        # @param key [String]
        # @param rows [Array<Row>]
        # @return [Boolean] whether this machine has other files there; a link that leads nowhere has none
        def differs?(key, rows)
          place = File.join(paths.agents, key)
          here = SafePath.plain_tree?(place) ? Row.of(key, place, rows.first.source) : []
          here.reject { ignored.include?(it.path) }.sort_by(&:path) != rows.sort_by(&:path)
        end
      end
    end
  end
end
