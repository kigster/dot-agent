# frozen_string_literal: true

require "digest"

module Dot
  module Agent
    class FileManifest
      # Brings the manifest up to date after a copy.
      #
      # Every machine writes it, and they need not agree: another version of
      # the gem, a command that ran on another day, a pull that failed. So a
      # machine changes the rows of an item only when it changed the item in
      # this run, or when there are none; otherwise two of them would undo each
      # other's rows for ever. And only a machine that read a source in this run
      # adds or drops rows of it: to any other, a skill without rows may be one
      # the source no longer has. The {Report} says what differs.
      #
      # It is written once, after everything was copied. Only the parts the run
      # covered change. What the source holds is listed, never what somebody
      # edited here.
      class Listing
        # @return [Hash{String => String}] who brings what no source does, by its place in ~/.agents
        OWN = { Copier::INSTRUCTIONS => "profile", "context" => "profile", "bin" => "dot-agent" }.freeze

        # @return [Array<Symbol>] the outcomes of an item this run wrote
        WRITTEN = %i[new updated replaced].freeze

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
          @listed = manifest.rows.reject { orphan?(it) || relabelled?(it) }.group_by(&:item)
        end

        # @return [Array<String>] the skills and plugins that `install` brings up to date, as `skills/tidy`:
        #   {Sources::Assembly#following}, and those listed for a source that no longer brings them
        def following = assembly.following | manifest.rows.select { relabelled?(it) }.map(&:item)

        # @param entries [Array<Copier::Entry, Copier::Bundle, Copier::Instructions>] the rows of the copy table this run covered
        # @param outcomes [Hash{String => Symbol}] what became of each item, as {Copier::Placer#outcomes}
        # @return [void]
        def update(entries, outcomes)
          covered = entries.map(&:label)
          @ignored = Ignored.new(paths:, assembly:).in(entries)
          others = manifest.rows.reject { covered.include?(it.label) }
          rows = entries.flat_map { present(it, outcomes) + absent(it, outcomes) } + one_per_path(others)
          Report.new(manifest:, paths:, assembly:, reporter:, ignored:).call(rows, outcomes)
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

        # @return [Array<String>] the paths no other machine gets, as {Ignored#in}
        attr_reader :ignored

        # @return [Hash{String => Array<Row>}] what the manifest has, by item, but for the rows of dropped sources
        attr_reader :listed

        # @param row [Row]
        # @return [Boolean] whether its source is no longer in the configuration
        def orphan?(row) = !OWN.key?(row.label) && !assembly.configured.include?(row.source)

        # @param row [Row]
        # @return [Boolean] whether another source brings its item now
        def relabelled?(row) = assembly.owners.key?(row.item) && assembly.moved?(row.item, row.source)

        # @param entry [Copier::Entry, Copier::Bundle, Copier::Instructions]
        # @param outcomes [Hash{String => Symbol}]
        # @return [Array<Row>] of the items its source has
        def present(entry, outcomes)
          return [] unless entry.present?

          keys(entry).flat_map do |key, item|
            source = OWN[entry.label] || assembly.owners[key]
            source ? rows_for(key, outcomes[key]) { offered(entry, key, item, source) } : []
          end
        end

        # @param entry [Copier::Entry, Copier::Bundle, Copier::Instructions]
        # @return [Hash{String => String, nil}] its items by their place under ~/.agents; AGENTS.md is one, with no file of its own
        def keys(entry) = entry.directory? ? entry.items.to_h { ["#{entry.label}/#{File.basename(it)}", it] } : { entry.label => nil }

        # @param key [String]
        # @param outcome [Symbol, nil]
        # @yieldreturn [Array<Row>] what the source has
        # @return [Array<Row>]
        def rows_for(key, outcome)
          known = listed.fetch(key, [])
          return one_per_path(known) if outcome == :gone

          # Two rows for a path are two machines' versions, merged by git: one of them has to be chosen, and whole.
          return known if known.any? && !WRITTEN.include?(outcome) && known.uniq(&:path).size == known.size
          return one_per_path(known) unless known.any? ? readable?(key) : listable?(key)

          # Installed before the manifest listed it. A copy nobody edited is
          # what the profile installed; an edited one is this machine's affair.
          return listable(Row.of(key, File.join(paths.agents, key), assembly.owners.fetch(key))) if known.empty? && outcome == :outdated

          yield
        end

        # @param key [String]
        # @return [Boolean] whether this run may give an item rows: it read its source
        def listable?(key) = OWN.key?(key.split("/").first) || assembly.read?(assembly.owners[key])

        # @param key [String]
        # @return [Boolean] whether this run may change the rows of an item: a file of the profile itself is
        #   as it is, whether or not the run read the whole source
        def readable?(key) = listable?(key) || assembly.source_of(key)&.local

        # @param entry [Copier::Entry, Copier::Bundle, Copier::Instructions]
        # @param key [String]
        # @param item [String, nil]
        # @param source [String]
        # @return [Array<Row>]
        def offered(entry, key, item, source)
          return [Row.new(path: ".agents/#{key}", sha256: Digest::SHA256.hexdigest(entry.text), source:)] unless item

          listable(Row.of(key, item, source))
        end

        # A file whose name a CSV line cannot hold is installed and not listed.
        #
        # @param rows [Array<Row>]
        # @return [Array<Row>]
        def listable(rows) = rows.reject { ignored.include?(it.path) || !it.valid?([it.label]) }

        # @param entry [Copier::Entry, Copier::Bundle, Copier::Instructions]
        # @param outcomes [Hash{String => Symbol}]
        # @return [Array<Row>] of the listed items its source does not have on this machine, and another may
        def absent(entry, outcomes)
          here = entry.present? ? keys(entry) : {}
          gone = listed.reject { |key, rows| here.key?(key) || rows.first.label != entry.label || outcomes[key] == :retired }
          one_per_path(gone.values.flatten.reject { settled?(it) })
        end

        # @param row [Row]
        # @return [Boolean] whether its source was read, and has the same for every machine
        def settled?(row)
          return row.source == "profile" && row.label != Copier::INSTRUCTIONS if OWN.key?(row.label)

          assembly.read?(row.source) && assembly.shared?(row.source)
        end

        # @param rows [Array<Row>] perhaps with two machines' rows for one path
        # @return [Array<Row>]
        def one_per_path(rows) = rows.group_by(&:path).values.map { |same| same.min_by(&:to_a) }

        # @param rows [Array<Row>]
        # @return [void]
        def write(rows)
          writer = Writer.new(paths.profile)
          return if rows.empty? || !writer.change?(rows)
          return reporter.note("#{PATH} would be updated") if dry_run

          writer.call(rows)
          reporter.note("#{PATH} is updated; `dota local commit` commits it")
        end
      end
    end
  end
end
