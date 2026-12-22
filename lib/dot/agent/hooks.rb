# frozen_string_literal: true

module Dot
  module Agent
    # Hooks: programs a coding agent runs at fixed points of a session. The
    # profile declares them once, in the `hooks:` section of its
    # configuration, in the format Claude Code and Codex share; this puts them
    # into each agent.
    #
    # Claude Code, Codex and Grok read JSON files that other programs write
    # too, so entries are merged in and a record kept of exactly which ones
    # dota added. Amp, opencode and Pi run plugins instead, so each gets one
    # generated TypeScript file. Nothing here ever runs a hook.
    #
    # @example
    #   hooks = Dot::Agent::Hooks.new(paths:, reporter:)
    #   hooks.install(configuration, ["claude"])
    #   hooks.installed #=> ["~/.claude/settings.json: PreToolUse(Bash) guard.sh"]
    #   hooks.remove
    class Hooks
      # @param section [Object] the parsed `hooks:` section
      # @return [Array<Entry>] one per handler, in file order
      # @raise [ConfigError] for anything no agent would read
      def self.parse(section) = Parser.new(section).call

      # @param matcher [String]
      # @return [Boolean] whether it is a list of names or a regular expression
      def self.matcher?(matcher) = Matcher.new(matcher).valid?

      # @param paths [Paths]
      # @param reporter [Reporter]
      def initialize(paths:, reporter:)
        @paths = paths
        @reporter = reporter
      end

      # Makes each agent hold the hooks the configuration declares, and none
      # that dota added earlier and the configuration no longer has.
      #
      # @param configuration [Sources::Configuration]
      # @param names [Array<String>] the agents to do; every configured one when empty
      # @param typescript [Boolean] also generate the plugins of Amp, opencode and Pi
      # @param dry_run [Boolean]
      # @return [void]
      # @raise [ConfigError] for an agent the configuration does not list, a
      #   script that is missing or not executable, or a file that cannot be merged into
      def install(configuration, names = [], typescript: false, dry_run: false)
        Installation.new(paths:, reporter:, configuration:, typescript:, dry_run:).call(names)
      end

      # Takes back everything {#install} added to any agent, and nothing else:
      # an entry or a plugin edited since stays, and is reported. It needs no
      # profile, only the record.
      #
      # @param dry_run [Boolean]
      # @return [void]
      # @raise [ConfigError] when the record or a file it names cannot be read
      def remove(dry_run: false)
        record = Record.load(paths.hooks_record)
        changes = destinations(record).map { it.plan(nil) }
        Changes.new(record:, reporter:, dry_run:).apply(changes)
      end

      # @return [Array<String>] a line for each thing {#remove} would take back
      # @raise [ConfigError] when the record, or a file it names, cannot be read
      def installed = destinations.flat_map(&:installed)

      # @return [Array<String>] a line for each thing dota added and somebody changed, which {#remove} leaves
      # @raise [ConfigError] when the record, or a file it names, cannot be read
      def edited = destinations.flat_map(&:edited)

      # @param directory [String]
      # @return [Array<String>] a line for each hook {#remove} leaves that runs something in the directory, dota's or not
      # @raise [ConfigError] when the record cannot be read
      def left_running(directory)
        claims = Record.load(paths.hooks_record).files
        leftovers = Leftovers.new(directory:, home: paths.home, config_home: paths.config_home)
        (claims.keys | Target.all(paths).values.map(&:path)).flat_map { leftovers.call(it, claims[it]) }
      end

      private

      # @param record [Record]
      # @return [Array<Destination>] every file dota added something to
      def destinations(record = Record.load(paths.hooks_record))
        record.files.map { |path, claim| Destination.for(path, claim, home: paths.home) }
      end

      # @return [Paths]
      attr_reader :paths

      # @return [Reporter]
      attr_reader :reporter
    end
  end
end
