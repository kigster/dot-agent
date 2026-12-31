# frozen_string_literal: true

module Dot
  module Agent
    # Links ~/.agents into ~/.claude: the second half of `install`, after the
    # copy has put ~/.agents in place.
    #
    #   ~/AGENTS.md          -> .agents/AGENTS.md
    #   ~/.claude/CLAUDE.md  -> ../.agents/AGENTS.md      and every other agent's, see {Instructions}
    #   ~/.claude/<dir>      -> ../.agents/<dir>          for each top-level folder
    #
    # It is a reconciler, not an installer: anything already correct is
    # reported and left alone, so the safe answer to "did I ever link that?" is
    # to run it again. It never replaces a real file or directory, and every
    # link it writes is relative, so the tree survives a different $HOME.
    #
    # @example
    #   summary = Dot::Agent::Linker.new(paths:, reporter:).call
    #   summary.linked #=> 3
    class Linker
      # Folders that exist as real directories in ~/.claude and take one link
      # per child rather than one for the whole folder. skills/ added after the
      # first link were invisible to Claude until this descended into them.
      #
      # plugins belongs here because ~/.claude/plugins is Claude's own, holding
      # installed_plugins.json, marketplaces/ and cache/. Linking the folder
      # whole would clobber that, or be skipped as a real directory and link
      # nothing; one link per bundle puts ours beside Claude's files.
      DESCEND_DIRS = %w[skills commands agents plugins].freeze

      # @param paths [Paths]
      # @return [Array<String>] every agent's instructions file, linked to ~/.agents/AGENTS.md
      def self.instruction_links(paths) = Instructions.targets(paths)

      # @param paths [Paths] reads agents, claude and home
      # @param reporter [Reporter] where every line goes
      # @param dry_run [Boolean] report what would happen, write nothing
      # @param overwrite [Boolean] also repoint symlinks aimed somewhere else; never
      #   touches a real file or directory
      # @param selection [Selection] :agents_md makes the instruction links;
      #   any other part makes the shared folder links
      def initialize(paths:, reporter:, dry_run: false, overwrite: false, selection: Selection.everything)
        @paths = paths
        @reporter = reporter
        @dry_run = dry_run
        @overwrite = overwrite
        @selection = selection
      end

      # Each call counts from zero, so one Linker can be run twice and report
      # the second run on its own.
      #
      # @return [Summary] what the run did, counted per outcome
      # @raise [MissingSourceError] when ~/.agents is missing on a real run, or
      #   has no AGENTS.md while the run links it
      # @raise [ConfigError] when the install record is not one dota wrote
      def call = recorded { Run.new(it).call }

      # Links items of ~/.agents one by one, by the same rules, and records the links.
      #
      # @param links [Hash{String => String}] the item under ~/.agents, by where its link goes
      # @return [void]
      # @raise [ConfigError] when the install record is not one dota wrote
      def link_items(links)
        recorded do |context|
          link = Link.new(context)
          links.each { |dest, source| link.call(source:, dest:, label: dest.start_with?("#{paths.home}/") ? "~#{dest.delete_prefix(paths.home)}" : dest) }
        end
      end

      private

      # @yieldparam context [Context] of a run that counts from zero
      # @return [Object] what the block returns
      # @raise [ConfigError] when the install record is not one dota wrote
      def recorded
        record = InstallRecord.load(paths)
        yield Context.new(paths:, reporter:, tally: Tally.new, dry_run:, overwrite:, selection:, record:)
      ensure
        # The links made before an error are recorded all the same.
        record.save if record && !dry_run
      end

      # @return [Paths]
      attr_reader :paths
      # @return [Reporter]
      attr_reader :reporter
      # @return [Boolean]
      attr_reader :dry_run
      # @return [Boolean]
      attr_reader :overwrite
      # @return [Selection]
      attr_reader :selection
    end
  end
end
