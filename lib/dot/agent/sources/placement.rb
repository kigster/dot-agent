# frozen_string_literal: true

module Dot
  module Agent
    class Sources
      # Puts what a fetched source carries into skills/ and plugins/, the way
      # its type says to.
      class Placement
        # What a dry run says about a source whose content is not there yet,
        # by type, each formatted with the source's name.
        #
        # @return [Hash{String => String}]
        PREVIEW = {
          "skills" => "%<name>s: not cloned yet — would install its skills after cloning",
          "plugin" => "%<name>s: not cloned yet — would install as plugins/%<name>s after cloning",
          "plugins" => "%<name>s: not cloned yet — would install every bundle under it after cloning"
        }.freeze

        # @param linker [Linker]
        # @param reporter [Reporter]
        # @param paths [Paths]
        # @param labels [Labels]
        # @param dry_run [Boolean]
        def initialize(linker:, reporter:, paths:, labels:, dry_run:)
          @linker = linker
          @reporter = reporter
          @paths = paths
          @labels = labels
          @dry_run = dry_run
          @fanout = SkillFanout.new(linker:, reporter:, skills: paths.skills)
          @bundles = BundleCopier.new(linker:, fanout:, reporter:, plugins: paths.plugins, dry_run:)
        end

        # A framework is handled before anything looks for content, because it
        # has none to look for: it installed itself wherever it pleased.
        #
        # @param checkout [Checkout] a source that has just been fetched
        # @return [String, nil] the owner whose contents were enumerated in full, and so can be pruned against
        def place(checkout)
          source = checkout.source
          return adopt_nothing(source) if source.framework?
          return report_missing(checkout) unless checkout.content?
          return unless contained?(checkout)

          report_empty(checkout) unless holds_anything?(checkout)
          case source.type
          when "skills" then place_skills(checkout)
          when "plugin" then bundles.copy(checkout.content_dir, source.name, source)
          when "plugins" then bundles.copy_all(checkout.content_dir, source)
          when "command" then place_command(checkout)
          end
          source.name
        rescue Regexp::TimeoutError
          reporter.bad("#{checkout.source.name}: a filter took too long to match (#{checkout.source.filter_summaries.join("; ")}); " \
                       "write a simpler one. What the source installed before stays")
          nil
        end

        private

        # @return [Linker]
        attr_reader :linker

        # @return [Reporter]
        attr_reader :reporter

        # @return [Paths]
        attr_reader :paths

        # @return [Labels]
        attr_reader :labels

        # @return [Boolean]
        attr_reader :dry_run

        # @return [SkillFanout]
        attr_reader :fanout

        # @return [BundleCopier]
        attr_reader :bundles

        # Fetched content is only known once it is fetched, so a source that
        # links outside itself is refused here, on its own: reported, nothing
        # placed, and not counted as reconciled, so what it installed before
        # stays.
        #
        # @param checkout [Checkout]
        # @return [Boolean]
        def contained?(checkout)
          SafePath.tree!(checkout.content_dir)
          true
        rescue ConfigError => e
          reporter.bad("#{checkout.source.name}: #{e.message}; nothing installed from it")
          false
        end

        # @param checkout [Checkout]
        # @return [void]
        def place_skills(checkout)
          source = checkout.source
          fanout.link(source, fanout.find(checkout.content_dir))
        end

        # Asked before any filter: a source whose filters leave nothing was
        # asked for that, and one that holds nothing was not.
        #
        # @param checkout [Checkout]
        # @return [Boolean] whether there is a skill or a plugin in it
        def holds_anything?(checkout)
          case checkout.source.type
          when "skills" then fanout.find(checkout.content_dir).any?
          when "plugin" then (Dir.children(checkout.content_dir) - %w[.git .gitkeep .DS_Store]).any?
          when "plugins" then bundles.found(checkout.content_dir).any?
          else fanout.find(checkout.skills_root).any? || bundles.found(checkout.plugins_root).any?
          end
        end

        # What it installed before is pruned all the same: the skills it linked
        # to are gone. A `local:` folder nobody has put anything in yet is no
        # mistake: the profile starts with empty ones, and every shipped
        # configuration names them. Hidden files in it do not count: a
        # `.gitkeep`, or what Finder leaves.
        #
        # @param checkout [Checkout]
        # @return [void]
        def report_empty(checkout)
          source = checkout.source
          return reporter.note("#{source.name}: #{source.local} is empty") if source.local && Dir.children(checkout.content_dir).all? { it.start_with?(".") }

          what = { "skills" => "no SKILL.md found", "plugin" => "nothing found", "plugins" => "no plugin found" }.fetch(source.type, "no skill or plugin found")
          reporter.bad("#{source.name}: #{what} anywhere under #{source.local || source.path || "."}")
        end

        # What a command wrote, adopted. The command has already run by the
        # time this is called, so from here on a command source is an ordinary
        # directory of skills and bundles, reconciled and pruned like any
        # other.
        #
        # @param checkout [Checkout]
        # @return [void]
        def place_command(checkout)
          source = checkout.source
          fanout.link(source, fanout.find(checkout.skills_root), label: "command") if source.adopts?("skills") && File.directory?(checkout.skills_root)
          bundles.copy_all(checkout.plugins_root, source) if source.adopts?("plugins") && File.directory?(checkout.plugins_root)
        end

        # Said so the run accounts for every source it was given, even the one
        # it takes nothing from.
        #
        # Its name comes back as fully enumerated, which it is: the set of what
        # dota took from it is empty, every time. A source that used to
        # be `type: command` and became a framework therefore has its old links
        # pruned, rather than left behind with nothing left to own them.
        #
        # @param source [Source]
        # @return [String] the source's name
        def adopt_nothing(source)
          reporter.note("#{source.name}: installed by its own command; dota adopts nothing from it")
          source.name
        end

        # @param checkout [Checkout]
        # @return [nil] nothing was enumerated
        def report_missing(checkout)
          source = checkout.source
          short = labels.short(checkout.content_dir)
          if source.command?
            message = dry_run ? "would install whatever the command writes into #{short}" : "the command wrote nothing to #{short} — it may need `-g` dropped, or `path:` set"
            dry_run ? reporter.note("#{source.name}: #{message}") : reporter.bad("#{source.name}: #{message}")
          elsif dry_run
            reporter.note(format(PREVIEW.fetch(source.type), name: source.name))
          else
            reporter.bad("#{source.name}: #{short} does not exist — check `path` in configuration.yml")
          end
          nil
        end
      end
    end
  end
end
