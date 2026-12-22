# frozen_string_literal: true

module Dot
  module Agent
    class Sources
      # What the work directory holds, and how much of the configuration that
      # accounts for: what the copy step needs to know about where a skill came from.
      #
      # @!attribute [r] owners
      #   @return [Hash{String => String}] `skills/tidy` or `plugins/tidy` => the source that brought it
      # @!attribute [r] previous
      #   @return [Hash{String => String}] the same, as it was before this run
      # @!attribute [r] sources
      #   @return [Array<Source>] every source in the configuration
      # @!attribute [r] reconciled
      #   @return [Array<String>] the names of those this run enumerated in full; one that could not be fetched is not here
      Assembly = Data.define(:owners, :previous, :sources, :reconciled) do
        # @param manifest [Manifest] what is in the work directory, and whose it is
        # @return [Hash{String => String}] `skills/tidy` => its source
        def self.owners_in(manifest)
          manifest.paths.to_h { |path, owner| ["#{File.basename(File.dirname(path))}/#{File.basename(path)}", owner] }
        end

        # @return [Array<String>] the name of every source in the configuration
        def configured = sources.map(&:name)

        # @param key [String] `skills/tidy`
        # @return [Source, nil] what brings it
        def source_of(key) = sources.find { it.name == owners[key] }

        # @return [Array<String>] the skills and plugins that `install` brings up to date: those from the
        #   profile itself, and those another source brings than before
        def following = owners.keys.select { source_of(it)&.local || (previous.key?(it) && moved?(it, previous[it])) }

        # @param key [String] `skills/tidy`
        # @param from [String] the source it came from
        # @return [Boolean] whether another source brings it now. A source this run could not read may
        #   still have it, so it has not moved then
        def moved?(key, from)
          owner = owners[key]
          owner != from && read?(owner) && (read?(from) || !configured.include?(from))
        end

        # @param name [String, nil]
        # @return [Boolean] whether this run read all of that source, and so knows what it has
        def read?(name) = reconciled.include?(name)

        # @param name [String]
        # @return [Boolean] whether that source gives every machine the same: a repository does, and the
        #   profile; a command leaves what it made that day, and the gem's skills depend on its version
        def shared?(name) = sources.any? { it.name == name && (it.repo || it.local) }
      end
    end
  end
end
