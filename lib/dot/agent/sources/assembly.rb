# frozen_string_literal: true

module Dot
  module Agent
    class Sources
      # What the work directory holds, and how much of the configuration that
      # accounts for: what the copy step needs to know about where a skill came from.
      #
      # @!attribute [r] owners
      #   @return [Hash{String => String}] `skills/tidy` or `plugins/tidy` => the source that brought it
      # @!attribute [r] configured
      #   @return [Array<String>] the name of every source in the configuration
      # @!attribute [r] reconciled
      #   @return [Array<String>] the sources this run enumerated in full; one that could not be fetched is not here
      # @!attribute [r] local
      #   @return [Array<String>] the names of the `local:` sources, whose files are in the profile itself
      Assembly = Data.define(:owners, :configured, :reconciled, :local) do
        # @param manifest [Manifest] what is in the work directory, and whose it is
        # @param configuration [Configuration]
        # @param reconciled [Array<String>]
        # @return [Assembly]
        def self.of(manifest, configuration, reconciled)
          owners = manifest.paths.to_h { |path, owner| ["#{File.basename(File.dirname(path))}/#{File.basename(path)}", owner] }
          sources = configuration.sources
          new(owners:, configured: sources.map(&:name), reconciled:, local: sources.select(&:local).map(&:name))
        end

        # @return [Array<String>] the skills and plugins that come from the profile itself, as `skills/tidy`
        def from_profile = owners.select { |_, owner| local.include?(owner) }.keys
      end
    end
  end
end
