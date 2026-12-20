# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Copier
      # The two checks that run before anything is copied, each of which can
      # stop the run: a sources build that produced no skills, and a ~/.agents
      # that is still a symlink to a checkout.
      class Preflight
        # Built by the sources build rather than shipped, and required: plugins/
        # can legitimately be absent, if nothing configured installs a bundle.
        REQUIRED = %i[skills].freeze

        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param dry_run [Boolean]
        # @param force [Boolean]
        # @param selection [Selection] which parts this run covers
        def initialize(paths:, reporter:, dry_run:, force:, selection:)
          @paths = paths
          @reporter = reporter
          @dry_run = dry_run
          @force = force
          @selection = selection
        end

        # A zero exit from the sources build does not mean it built anything:
        # seeding a configuration and stopping so somebody can read it is a
        # success too. What settles it is whether the directory is there. A dry
        # run builds nothing, so it is not asked.
        #
        # @return [void]
        # @raise [NotBuilt] when a required directory is missing
        def require_built!
          return if dry_run

          missing = REQUIRED.find { selection.include?(it) && !Dir.exist?(paths.public_send(it)) }
          refuse_unbuilt(missing) if missing
        end

        # Replaces a symlinked ~/.agents with nothing, so the copy can make a
        # real directory there, but only when told to.
        #
        # @return [void]
        # @raise [LinkedHome] when ~/.agents is a symlink and force is off
        def release_link!
          return unless File.symlink?(paths.agents)

          refuse_link unless force
          reporter.warn("replacing the symlink at #{paths.agents}")
          FileUtils.rm(paths.agents) unless dry_run
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [Boolean]
        attr_reader :dry_run

        # @return [Boolean]
        attr_reader :force

        # @return [Selection]
        attr_reader :selection

        # @param name [String]
        # @return [void]
        # @raise [NotBuilt]
        def refuse_unbuilt(name)
          explain("#{name}/ is generated from the profile's configuration, not shipped,",
                  "so a fresh machine has none until the sources build makes it.")
          explain("Copying without it would install a tree with no #{name} in it and",
                  "call that success, so this stops here instead.")
          raise NotBuilt, "no #{name}/ to copy"
        end

        # @return [void]
        # @raise [LinkedHome]
        def refuse_link
          explain("That is a link to a checkout, where this step installs a directory of copies.",
                  "Replacing it with a real directory is what this step is for, but it",
                  "is not something to do without meaning to: pass --overwrite.")
          raise LinkedHome, "#{paths.agents} is a symlink to #{File.readlink(paths.agents)}"
        end

        # @param lines [Array<String>]
        # @return [void]
        def explain(*lines) = lines.each { reporter.say("  #{reporter.paint(it, 33)}") }
      end
    end
  end
end
