# frozen_string_literal: true

module Dot
  module Agent
    class Sources
      # Copies plugin bundles into plugins/.
      #
      # A bundle is installed as one copy, not a symlink into staging, whose
      # checkout `--refetch` replaces. Its own `skills/` subdirectory, if it has one, is then
      # fanned out the same way an external skills source is: a plugin's
      # skills are still just skills, reachable without knowing which plugin
      # they came from.
      #
      # `include_skills`/`exclude_skills` govern that fan-out, and
      # `include_plugins`/`exclude_plugins` govern the copy, but neither ever
      # reaches inside a bundle: it stays whole because it is one unit with its
      # own manifest, and half a plugin is not a smaller plugin.
      class BundleCopier
        # @param linker [Linker]
        # @param fanout [SkillFanout]
        # @param reporter [Reporter]
        # @param plugins [String] the plugins/ directory
        # @param dry_run [Boolean]
        def initialize(linker:, fanout:, reporter:, plugins:, dry_run:)
          @linker = linker
          @fanout = fanout
          @reporter = reporter
          @plugins = plugins
          @dry_run = dry_run
        end

        # Every child directory of `dir`, as its own bundle.
        #
        # @param dir [String] a directory of bundles
        # @param source [Source]
        # @return [void]
        def copy_all(dir, source)
          found(dir).each { copy(File.join(dir, it), it, source) }
        end

        # @param dir [String]
        # @return [Array<String>] the names of the bundles in it, sorted; none when it does not exist
        def found(dir)
          return [] unless File.directory?(dir)

          Dir.children(dir).sort.select { !it.start_with?(".") && File.directory?(File.join(dir, it)) }
        end

        # One bundle, copied whole into `plugins/<name>`, and its own skills
        # fanned out afterwards if this source adopts skills as well.
        #
        # A command source can write several bundles at once, which is why this
        # takes the directory and the name rather than reading both off the
        # source.
        #
        # @param bundle_dir [String] the bundle as it sits in staging
        # @param name [String] what it installs as
        # @param source [Source] whose filter and manifest owner apply
        # @return [void]
        def copy(bundle_dir, name, source)
          unless source.wants?("plugins", name)
            reporter.note("#{source.name}: #{source.filter_summary("plugins")} skipped plugins/#{name}")
            return
          end

          dest = File.join(plugins, name)
          reporter.note("#{source.name}: installing plugin -> plugins/#{name}")
          claimed = linker.claim(bundle_dir, dest, owner: source.name) { Copier.copy(bundle_dir, dest) }
          reporter.ok("plugins/#{name}") if claimed

          return unless (claimed || linker.refused?(dest)) && source.adopts?("skills")

          # The skills that the filters admit are wanted whether or not the
          # copy could be made: from an edited copy, which stays as it is, or
          # from the source when what stands there is not dota's.
          from_copy = linker.edited?(dest, source.name) || (claimed && !dry_run)
          skills_root = File.join(from_copy ? dest : bundle_dir, "skills")
          fanout.link(source, fanout.find(skills_root), label: "plugin") if File.directory?(skills_root)
        end

        private

        # @return [Linker]
        attr_reader :linker

        # @return [SkillFanout]
        attr_reader :fanout

        # @return [Reporter]
        attr_reader :reporter

        # @return [String]
        attr_reader :plugins

        # @return [Boolean]
        attr_reader :dry_run
      end
    end
  end
end
