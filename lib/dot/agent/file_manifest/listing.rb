# frozen_string_literal: true

require "digest"

module Dot
  module Agent
    class FileManifest
      # Brings the manifest up to date after a copy, and says what a person
      # should know: a skill it did not list, and an installed one that is not
      # what it lists.
      #
      # It is written once, after everything was copied. Only the parts the run
      # covered change. What the source holds is listed, never what somebody
      # edited here; an installed skill the run skipped keeps its rows, since
      # another machine may have listed a newer one.
      class Listing
        # @return [Hash{String => String}] who brings what no source does, by its place in ~/.agents
        OWN = { Copier::INSTRUCTIONS => "profile", "context" => "profile", "bin" => "dot-agent" }.freeze

        # @param manifest [FileManifest]
        # @param paths [Paths]
        # @param assembly [Sources::Assembly]
        # @param reporter [Reporter]
        # @param dry_run [Boolean]
        def initialize(manifest:, paths:, assembly:, reporter:, dry_run:)
          @manifest = manifest
          @paths = paths
          @assembly = assembly
          @reporter = reporter
          @dry_run = dry_run
          @listed = manifest.rows.group_by(&:item)
        end

        # @param entries [Array<Copier::Entry, Copier::Bundle, Copier::Instructions>] the rows of the copy table this run covered
        # @param outcomes [Hash{String => Symbol}] what became of each skill and plugin, as {Copier::Placer#outcomes}
        # @return [void]
        def update(entries, outcomes)
          covered = entries.map(&:label)
          kept = manifest.rows.reject { covered.include?(it.label) }
          rows = entries.flat_map { it.generated? ? assembled(it, outcomes) : own(it) } + one_per_path(kept)
          warn_unlisted(outcomes)
          warn_different(rows, outcomes)
          write(rows)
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

        # @return [Boolean]
        attr_reader :dry_run

        # @return [Hash{String => Array<Row>}] what the manifest had, by item
        attr_reader :listed

        # @param entry [Copier::Bundle, Copier::Entry, Copier::Instructions]
        # @return [Array<Row>]
        def own(entry)
          return [] unless entry.present?

          source = OWN.fetch(entry.label)
          return [Row.new(path: ".agents/#{entry.label}", sha256: Digest::SHA256.hexdigest(entry.text), source:)] unless entry.directory?

          valid(entry.items.flat_map { Row.of("#{entry.label}/#{File.basename(it)}", it, source) })
        end

        # @param entry [Copier::Entry] skills or plugins
        # @param outcomes [Hash{String => Symbol}]
        # @return [Array<Row>]
        def assembled(entry, outcomes)
          items = entry.present? ? entry.items.to_h { ["#{entry.label}/#{File.basename(it)}", it] } : {}
          items.select { |key, _| assembly.owners.key?(key) }.flat_map { |key, item| rows_for(key, item, outcomes[key]) } + unseen(entry.label, items)
        end

        # @param key [String]
        # @param item [String] where the sources build put it
        # @param outcome [Symbol, nil]
        # @return [Array<Row>]
        def rows_for(key, item, outcome)
          offered = valid(Row.of(key, item, assembly.owners.fetch(key)))
          return offered unless Copier::Placer::SKIPPED.include?(outcome)
          return one_per_path(listed[key], offered) if listed.key?(key)

          # Installed before the manifest listed it. A copy nobody edited is
          # what the profile installed; an edited one is this machine's affair.
          outcome == :outdated ? valid(Row.of(key, File.join(paths.agents, key), assembly.owners.fetch(key))) : offered
        end

        # What this machine did not see this time: a source it could not
        # fetch, or whose command it did not run, still installs what it did.
        #
        # @param label [String]
        # @param items [Hash{String => String}]
        # @return [Array<Row>]
        def unseen(label, items)
          rows = manifest.rows.select { it.label == label && !items.key?(it.item) }
          one_per_path(rows.select { assembly.configured.include?(it.source) && !assembly.reconciled.include?(it.source) })
        end

        # @param rows [Array<Row>] perhaps with two machines' rows for one path
        # @param preferred [Array<Row>] the ones to choose when they are among them
        # @return [Array<Row>]
        def one_per_path(rows, preferred = [])
          rows.group_by(&:path).values.map { |same| (same & preferred).first || same.min_by(&:to_a) }
        end

        # A file whose name a CSV line cannot hold is installed and not listed.
        #
        # @param rows [Array<Row>]
        # @return [Array<Row>]
        def valid(rows) = rows.select { it.valid?([it.label]) }

        # @param outcomes [Hash{String => Symbol}]
        # @return [void]
        def warn_unlisted(outcomes)
          return if manifest.fresh?

          outcomes.each do |key, outcome|
            source = assembly.owners[key]
            next if source.nil? || listed.key?(key)

            doing = Copier::Placer::SKIPPED.include?(outcome) ? "it is already here, and is added" : "installed all the same, and added"
            reporter.warn(reporter.paint("#{key} from #{source} is not in the file manifest: #{doing}", "1;33"))
          end
        end

        # @param rows [Array<Row>] the manifest as it will be
        # @param outcomes [Hash{String => Symbol}]
        # @return [void]
        def warn_different(rows, outcomes)
          wanted = rows.group_by(&:item)
          different = outcomes.select { |_, outcome| Copier::Placer::SKIPPED.include?(outcome) }.keys.select do |key|
            wanted.key?(key) && wanted[key].sort_by(&:path) != installed(key, wanted[key].first.source).sort_by(&:path)
          end
          return if different.empty?

          reporter.warn("already installed, and not what the file manifest lists: #{different.join(", ")}. `dota refresh` updates what nobody " \
                        "edited; `dota install --overwrite` replaces the rest too, saving it first")
        end

        # @param key [String]
        # @param source [String]
        # @return [Array<Row>] what this machine has; none for a link that leads nowhere
        def installed(key, source)
          place = File.join(paths.agents, key)
          SafePath.plain_tree?(place) ? Row.of(key, place, source) : []
        end

        # @param rows [Array<Row>]
        # @return [void]
        def write(rows)
          return if dry_run || rows.empty? || !Writer.new(paths.profile).call?(rows)

          reporter.note("#{PATH} is updated; commit it with your profile")
        end
      end
    end
  end
end
