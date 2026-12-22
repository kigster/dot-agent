# frozen_string_literal: true

module Dot
  module Agent
    class Removal
      # What a removal will delete and what it will leave, worked out from the
      # {InstallRecord} and the disk, and shown before anything happens.
      class Plan
        # @return [Hash{Symbol => String}] why something recorded is left, by {InstallRecord#status}
        REASONS = {
          changed: "changed since dota installed it",
          mixed: "dota did not write it, and something beside it changed since",
          through_link: "a folder on the way to it is a symbolic link",
          elsewhere: "not a place dota links from in this environment"
        }.freeze

        # @param record [InstallRecord]
        # @param backups [Array<String>] old configurations that go with the profile
        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param hooks [InstalledHooks]
        # @raise [ConfigError] when a file with hooks in it cannot be read
        def initialize(record:, backups:, paths:, reporter:, hooks: InstalledHooks.new(paths:, reporter:))
          @record = record
          @hooks = hooks
          @recorded = record.rows.dup
          @backups = backups
          @home = File.expand_path(paths.home)
          @agents = File.expand_path(paths.agents)
          @reporter = reporter
          @statuses = record.rows.to_h { [it, status(it)] }
        end

        # @return [InstallRecord]
        attr_reader :record

        # @return [Array<InstallRecord::Row>] the record as it was when the plan was made
        attr_reader :recorded

        # @return [Array<String>]
        attr_reader :backups

        # @return [InstalledHooks]
        attr_reader :hooks

        # @return [Array<InstallRecord::Row>] what is still as dota installed it, and nothing else
        def removable = with(:unchanged)

        # What dota found here and did not write may be the only copy of
        # somebody's work, so it is moved to ~/.agents/.backups, never deleted.
        #
        # @return [Hash{String => Array<InstallRecord::Row>}] the rows of each such skill, plugin or file, by its path
        def found = items(with(:found))

        # @param row [InstallRecord::Row]
        # @return [Symbol] {InstallRecord#status}; for something unchanged that dota did not write `:found`,
        #   or `:mixed` when the skill it is in is not as it was
        def status(row)
          seen = record.status(row)
          return seen unless seen == :unchanged && row.adopted?

          record.unchanged?(item_of(record.path_of(row))) ? :found : :mixed
        end

        # @return [Array<InstallRecord::Row>] what is no longer there, perhaps because an earlier run was stopped
        def gone = with(:gone)

        # @param profile [Profile] listed last, as it is removed last
        # @return [void]
        def show(profile)
          reporter.warn("there is no install record in #{tilde(agents)}, so no installed file or link is removed") if record.rows.empty?
          reporter.say(reporter.paint("To be removed", 1))
          items(removable).each { |path, rows| reporter.say("    #{tilde(path)}#{" (#{rows.size} files)" if rows.size > 1}") }
          found.each_key { reporter.say("    #{tilde(it)} (moved to #{tilde(agents)}/.backups: dota did not write it)") }
          hooks.show
          reporter.say("    #{tilde(profile.path)} (the local profile#{"; #{profile.checkout} is kept" if profile.checkout})")
          backups.each { reporter.say("    #{tilde(it)} (an old configuration, saved nowhere else)") }
          report_kept
          hooks.show_kept(profile.path)
        end

        # @param row [InstallRecord::Row]
        # @param status [Symbol]
        # @return [void]
        def report(row, status) = keep(record.path_of(row), REASONS.fetch(status))

        # @param path [String] a copied file
        # @return [String] ~/.agents/skills/tidy for a file in it, ~/.agents/AGENTS.md as it is
        def item_of(path) = File.join(agents, *path.delete_prefix("#{agents}/").split("/").first(2))

        private

        # @return [Hash{InstallRecord::Row => Symbol}] as they were when the plan was made
        attr_reader :statuses

        # @return [String]
        attr_reader :home

        # @return [String]
        attr_reader :agents

        # @return [Reporter]
        attr_reader :reporter

        # @param status [Symbol]
        # @return [Array<InstallRecord::Row>]
        def with(status) = statuses.select { |_, found| found == status }.keys

        # A skill of forty files is one line.
        #
        # @param rows [Array<InstallRecord::Row>]
        # @return [Hash{String => Array<InstallRecord::Row>}] them, by the item each belongs to
        def items(rows) = rows.group_by { it.link? ? record.path_of(it) : item_of(record.path_of(it)) }

        # @return [void]
        def report_kept
          statuses.each { |row, status| report(row, status) if REASONS.key?(status) }
          recorded = record.rows.map { record.path_of(it) }
          copied = items((removable + with(:changed) + with(:mixed)).reject(&:link?)).keys.select { File.directory?(it) && !File.symlink?(it) }
          (copied.flat_map { files_in(it) } - recorded).each { keep(it, "dota did not install it") }
        end

        # @param path [String]
        # @return [Array<String>] every file and link in it; a `.git` folder as one
        def files_in(path)
          return [path] if File.symlink?(path) || !File.directory?(path) || File.basename(path) == ".git"

          Dir.children(path).sort.flat_map { files_in(File.join(path, it)) }
        end

        # @param path [String]
        # @param reason [String]
        # @return [void]
        def keep(path, reason) = reporter.warn("#{tilde(path)} kept: #{reason}")

        # @param path [String]
        # @return [String] with the home directory shown as ~
        def tilde(path) = path.start_with?("#{home}/") ? "~#{path.delete_prefix(home)}" : path
      end
    end
  end
end
