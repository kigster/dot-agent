# frozen_string_literal: true

module Dot
  module Agent
    class Sources
      # One source as it sits in the staging directory: where it is cloned to,
      # or where its command runs, and where inside that its skills and
      # bundles are.
      #
      # @!attribute [r] source
      #   @return [Source]
      # @!attribute [r] staging
      #   @return [String] the staging directory every source lives under
      # @!attribute [r] origin
      #   @return [String, nil] where a bundled or profile-local source already
      #     is; nil for one that is fetched into staging
      Checkout = Data.define(:source, :staging, :origin) do
        # @param source [Source]
        # @param staging [String]
        # @param origin [String, nil]
        def initialize(source:, staging:, origin: nil) = super

        # @return [String] where this source is read from: its origin, or the
        #   directory in staging it is cloned to or runs its command in
        def dir = origin || SafePath.child!(staging, source.name)

        # @return [Boolean] whether a clone is already there
        def repo? = File.directory?(File.join(dir, ".git"))

        # @return [String] the directory inside the clone this source actually installs from
        def content_dir
          return SafePath.child!(dir, source.path) if source.path
          return dir unless source.command?

          # Whichever root the command actually wrote to. The first is the
          # fallback when it wrote neither, so a message about what is missing
          # names something.
          candidates = Vocabulary::COMMAND_ROOTS.map { SafePath.child!(dir, it) }
          candidates.find { File.directory?(it) } || candidates.first
        end

        # @return [Boolean] whether there is anything to install from
        def content? = File.directory?(content_dir)

        # Whether the source's command has already run, and so is not run
        # again until `--refetch`.
        #
        # A command source has run once it has left something to adopt. A
        # framework may leave nothing in its directory at all, installing
        # elsewhere, so its directory existing is the only record there is.
        # Either way the directory exists only once a run succeeded: the
        # fetcher runs every command in scratch and publishes it on success.
        #
        # @return [Boolean]
        def ran?
          return File.directory?(dir) if source.framework?

          content? && !Dir.empty?(content_dir)
        end

        # @return [String] where this source's loose skills are
        def skills_root = source.command? ? File.join(content_dir, "skills") : content_dir

        # @return [String] where this source's plugin bundles are
        def plugins_root = File.join(content_dir, "plugins")
      end
    end
  end
end
