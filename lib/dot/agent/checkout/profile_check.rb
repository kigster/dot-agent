# frozen_string_literal: true

module Dot
  module Agent
    module Checkout
      # Whether a cloned directory is a profile: it carries the marker file
      # and the configuration `install` reads, both regular files in real
      # folders. A link would let `install` read a configuration from outside
      # the profile.
      # The names come from {Paths}, so what counts as a profile is defined
      # in one place.
      #
      # @!attribute [r] paths
      #   @return [Paths] its `profile` is the directory to check
      ProfileCheck = Data.define(:paths) do
        # @param configured [Boolean] whether the configuration has to be there; a new profile has none
        # @return [Array<String>] what is wrong with each required file, relative to the profile;
        #   empty when the directory is a profile
        def problems(configured: true)
          [paths.marker, *(paths.config_file if configured)].filter_map do |file|
            name = file.delete_prefix("#{paths.profile}/")
            folder = File.dirname(name)
            next "#{folder} as a symbolic link" if folder != "." && kind(File.dirname(file)) == :link

            case kind(file)
            when :file then next
            when :missing then "no #{name}"
            when :link then "#{name} as a symbolic link"
            else "#{name} that is not a regular file"
            end
          end
        end

        # @param repository [Repository] named in the message
        # @param configured [Boolean] as {#problems} takes it
        # @return [void]
        # @raise [ConfigError] naming each problem
        def verify!(repository, configured: true)
          found = problems(configured:)
          return if found.empty?

          raise ConfigError, "#{repository.display} is not a dot-agent profile: it has #{found.join(" and ")}. " \
                             "Nothing was written"
        end

        private

        # @param file [String]
        # @return [Symbol] :file, :link, :missing or :other, without following a link
        def kind(file)
          stat = File.lstat(file)
          return :link if stat.symlink?

          stat.file? ? :file : :other
        rescue SystemCallError
          :missing
        end
      end
    end
  end
end
