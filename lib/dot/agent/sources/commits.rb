# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Sources
      # `config/source-commits.csv` in the profile: the commit each repository
      # is at. It is committed with the profile, so every machine installs the
      # same files: `install` checks out what is recorded here, and only
      # `refresh` moves it.
      #
      # Two machines may each have moved a source. git keeps the rows of both,
      # and the one recorded last counts, on every machine alike.
      class Commits
        # @return [String] where it is in the profile
        PATH = "config/source-commits.csv"

        # @param profile [String] the profile directory
        # @return [Commits] what the profile has, or an empty one
        # @raise [ConfigError] when the file is a link, is in conflict, or is not one dota wrote
        def self.load(profile)
          root = File.realpath(profile)
          new(profile: root, rows: Table.read(SafePath.child!(root, PATH)))
        end

        # @param profile [String] without links
        # @param rows [Array<Row>]
        def initialize(profile:, rows:)
          @profile = profile
          @rows = rows
        end

        # @param source [Source]
        # @return [String, nil] the commit it is to be at; nil when none is recorded for its address
        def of(source) = row(source)&.commit

        # The new row takes the place of the source's others, which {#save}
        # would drop all the same: after a row of the last second it can have
        # it is only as late, and must not lose on its commit.
        #
        # @param source [Source]
        # @param commit [String]
        # @return [void]
        def record(source, commit)
          previous = row(source)
          return if previous&.commit == commit

          rows.reject! { it.for?(source) }
          rows << Row.after(previous, source: source.name, repo: Agent::Checkout.mask(source.repo), commit:)
        end

        # @param sources [Array<Source>] every source in the configuration
        # @return [Boolean] whether {#save} would change the file
        def change?(sources)
          File.exist?(file) ? File.binread(file) != text(sources).b : kept(sources).any?
        end

        # Writes one row for each of the sources that has one. The row of any
        # other source, or of an address a source had before, goes.
        #
        # @param sources [Array<Source>] every source in the configuration
        # @return [void]
        def save(sources)
          FileUtils.mkdir_p(File.dirname(file))
          UnionMerge.add(profile, PATH) unless File.exist?(file)
          SafePath.write_atomically(file, text(sources))
        end

        private

        # @return [String]
        attr_reader :profile

        # @return [Array<Row>]
        attr_reader :rows

        # @return [String]
        # @raise [ConfigError] when it is a link
        def file = SafePath.child!(profile, PATH)

        # The commit breaks a tie, so that two machines still agree.
        #
        # @param source [Source]
        # @return [Row, nil]
        def row(source) = rows.select { it.for?(source) }.max_by { [it.time, it.commit] }

        # @param sources [Array<Source>]
        # @return [Array<Row>]
        def kept(sources) = sources.select(&:repo).filter_map { row(it) }

        # @param sources [Array<Source>]
        # @return [String]
        def text(sources) = Table.generate(kept(sources))
      end
    end
  end
end
