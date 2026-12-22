# frozen_string_literal: true

module Dot
  module Agent
    # Where each coding agent keeps the skills and plugins that people add, and
    # what in those folders is the agent's own. Everything that reads or removes
    # somebody's skills asks here, so a path is written down once.
    #
    # It is a list of what may be looked at, not of what may not: a folder that
    # is not a {Place} is never read or touched, whatever it holds. Each path is
    # from the agent's own documentation or source:
    #
    # - Claude Code: https://code.claude.com/docs/en/skills and
    #   https://code.claude.com/docs/en/plugins/loading#find-plugins-on-disk
    # - Codex: https://learn.chatgpt.com/docs/build-skills; `$CODEX_HOME/skills`, still read, and its
    #   `.system`, are in codex-rs/ext/skills/src/host_roots.rs and codex-rs/skills/src/lib.rs
    # - Amp: https://ampcode.com/docs/customize/skills and https://ampcode.com/docs/plugin-api
    # - opencode: https://opencode.ai/docs/skills and https://opencode.ai/docs/plugins; the singular
    #   folder names are in packages/core/src/config/plugin/skill.ts and plugin/source-directory.ts
    # - Grok: https://docs.x.ai/build/features/skills-plugins-marketplaces, and the user guide it installs
    # - Antigravity: https://antigravity.google/docs/skills, the App's and the older folders included.
    #   Its plugins are not here: those people add are in one folder with those `agy` installed
    #   (https://antigravity.google/docs/plugins)
    # - Pi: https://github.com/earendil-works/pi/tree/main/packages/coding-agent/docs, whose
    #   environment-variables page has `PI_CODING_AGENT_DIR`
    #
    # @example
    #   homes = Dot::Agent::AgentHomes.new(paths)
    #   homes.named("codex").places.flat_map(&:items).map(&:path) #=> ["/home/alan/.codex/skills/tidy"]
    class AgentHomes
      # Folders in ~/.claude/skills that are Claude Code's, in any capitalization.
      #
      # @return [Array<String>]
      CLAUDE_SKILLS = %w[synced].freeze

      # Folders in ~/.claude/plugins that are Claude Code's, in any capitalization.
      #
      # @return [Array<String>]
      CLAUDE_PLUGINS = %w[cache marketplaces data synced store mcpb].freeze

      # The plugin `dota hooks` generates for Amp, opencode and Pi: dota's own, and in its own record.
      #
      # @return [String]
      HOOKS_PLUGIN = "dota-hooks.ts"

      # @param paths [Paths]
      def initialize(paths)
        @paths = paths
      end

      # @return [Array<Home>] every agent known here, in the order they are reported
      def agents = @agents ||= [claude, codex, amp, opencode, grok, pi, antigravity]

      # @param name [String] as the configuration's `agents:` spells it
      # @return [Home, nil] nil for an agent not known here
      def named(name) = agents.find { it.name == name }

      # ~/.agents, which every agent known here but Claude Code reads and none
      # owns. `install` may link ~/.claude/skills or ~/.claude/plugins to it as a
      # whole, and what Claude Code keeps there is then in here.
      #
      # @return [Home]
      def shared
        @shared ||= home(name: "shared", label: ".agents", root: paths.agents,
                         places: [skills(paths.agents, reserved: CLAUDE_SKILLS), bundles(paths.agents, reserved: CLAUDE_PLUGINS)])
      end

      # @return [Array<Home>] {#agents}, and {#shared} last
      def all = [*agents, shared]

      # @param real [String] an absolute path with its links resolved
      # @return [Boolean] whether it is, or is in, a folder an agent keeps for itself
      def agents_own?(real)
        own_folders.any? { real == it || real.start_with?("#{it}/") }
      end

      # A skill that is, or holds, one of these folders is no skill: copying it
      # would copy the machine, and deleting it would delete dota or the home.
      #
      # @param real [String] an absolute path with its links resolved
      # @return [Boolean]
      def holds_a_home?(real)
        [paths.home, paths.profile, paths.work, *all.map(&:root)].any? do |folder|
          File.exist?(folder) && "#{File.realpath(folder)}/".start_with?("#{real}/")
        end
      end

      private

      # @return [Paths]
      attr_reader :paths

      # @return [Array<String>] every agent's own folders, with their links resolved
      def own_folders = @own_folders ||= agents.flat_map(&:own).select { File.exist?(it) }.map { File.realpath(it) }

      # @return [Home]
      def claude
        root = paths.claude
        home(name: "claude", label: ".claude", root:, marketplace: true,
             own: ["skills/.trash", "plugins/.trash", *CLAUDE_SKILLS.map { "skills/#{it}" }, *CLAUDE_PLUGINS.map { "plugins/#{it}" }],
             places: [skills(root, depth: 1, reserved: CLAUDE_SKILLS), bundles(root, reserved: CLAUDE_PLUGINS, manifest: true)])
      end

      # Codex has no folder for plugins people add: all come from a marketplace.
      #
      # @return [Home]
      def codex
        home(name: "codex", label: ".codex", root: paths.codex, marketplace: true,
             own: %w[skills/.system plugins], places: [skills(paths.codex)])
      end

      # Amp reads ~/.config whatever XDG_CONFIG_HOME says.
      #
      # @return [Home]
      def amp
        root = File.join(paths.home, ".config", "amp")
        everyones = File.join(paths.home, ".config", "agents")
        home(name: "amp", label: ".amp", root:,
             places: [skills(root), skills(everyones, label: "config-agents-skills"), scripts(root, "plugins")])
      end

      # @return [Home]
      def opencode
        root = File.join(paths.config_home, "opencode")
        home(name: "opencode", label: ".opencode", root:, own: %w[node_modules],
             places: [skills(root), skills(root, folder: "skill"), scripts(root, "plugins"), scripts(root, "plugin")])
      end

      # @return [Home]
      def grok
        root = paths.grok
        home(name: "grok", label: ".grok", root:, marketplace: true,
             own: %w[bundled installed-plugins marketplace-cache plugin-data plugins/marketplaces],
             places: [skills(root), bundles(root, reserved: %w[marketplaces])])
      end

      # Pi calls its plugins extensions.
      #
      # @return [Home]
      def pi
        root = paths.pi_agent
        home(name: "pi", label: ".pi", root:, marketplace: true, own: %w[npm git],
             places: [skills(root), scripts(root, "extensions", label: "plugins")])
      end

      # A folder of versions, `<package>/<version>/SKILL.md`, is no skill by
      # itself, so only the folders directly in each place count.
      #
      # @return [Home]
      def antigravity
        root = File.join(paths.home, ".gemini")
        home(name: "antigravity", label: ".gemini", root:, own: %w[config/plugins extensions],
             places: { "config/skills" => "skills", "antigravity/skills" => "antigravity-skills",
                       "antigravity-cli/skills" => "antigravity-cli-skills", "skills" => "gemini-skills" }
                       .map { |folder, label| skills(root, folder:, label:, depth: 1) })
      end

      # @param root [String]
      # @param own [Array<String>] relative to root
      # @param marketplace [Boolean]
      # @param rest [Hash] the other attributes of a {Home}
      # @return [Home]
      def home(root:, own: [], marketplace: false, **rest)
        Home.new(root: File.expand_path(root), own: own.map { File.expand_path(it, root) }, marketplace:, **rest)
      end

      # @param root [String]
      # @param folder [String]
      # @param label [String]
      # @param depth [Integer]
      # @param reserved [Array<String>]
      # @return [Place]
      def skills(root, folder: "skills", label: folder, depth: 5, reserved: [])
        place(root, folder, kind: :skills, shape: Shape::SKILL, label:, depth:, reserved:)
      end

      # @param root [String]
      # @param reserved [Array<String>]
      # @param manifest [Boolean] whether only a folder with a manifest counts
      # @return [Place]
      def bundles(root, reserved: [], manifest: false)
        place(root, "plugins", kind: :plugins, shape: manifest ? Shape::MANIFEST : Shape::BUNDLE, reserved:)
      end

      # @param root [String]
      # @param folder [String]
      # @param label [String]
      # @return [Place]
      def scripts(root, folder, label: folder)
        place(root, folder, kind: :plugins, shape: Shape::SCRIPT, label:, reserved: [HOOKS_PLUGIN])
      end

      # @param root [String]
      # @param folder [String]
      # @param label [String]
      # @param depth [Integer]
      # @param reserved [Array<String>]
      # @param rest [Hash] the other attributes of a {Place}
      # @return [Place]
      def place(root, folder, label: folder, depth: 1, reserved: [], **rest)
        root = File.expand_path(root)
        Place.new(directory: File.join(root, folder), root:, home: File.expand_path(paths.home), label:, depth:, reserved:, **rest)
      end
    end
  end
end
