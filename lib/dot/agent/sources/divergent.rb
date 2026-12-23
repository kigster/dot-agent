# frozen_string_literal: true

module Dot
  module Agent
    class Sources
      # The installed skills and plugins that nobody edited and that are not
      # what the work directory holds: `install` leaves them as they are when
      # the recorded commit moves, and `install --overwrite` replaces them.
      # What is installed may be older than the recorded commit, or newer.
      class Divergent
        # @param paths [Paths]
        # @param manifest [Manifest] what is in the work directory, and whose it is
        def initialize(paths:, manifest:)
          @paths = paths
          @owners = Assembly.owners_in(manifest)
        end

        # @param source [Source]
        # @return [Array<String>] its skills and plugins that are not what the work directory holds, as `skills/tidy`
        # @raise [ConfigError] when the install record is not one dota wrote
        def keys(source) = owners.filter_map { |key, owner| key if owner == source.name && divergent?(key) }.sort

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Hash{String => String}] `skills/tidy` => its source
        attr_reader :owners

        # @return [InstallRecord]
        def record = @record ||= InstallRecord.load(paths)

        # @param key [String]
        # @return [Boolean] never for a link that leads nowhere: its source failed, and has nothing else
        def divergent?(key)
          installed = File.join(paths.agents, key)
          held = SafePath.content_fingerprint(File.join(paths.work, key))
          !held.nil? && record.unchanged?(installed) && SafePath.content_fingerprint(installed) != held
        end
      end
    end
  end
end
