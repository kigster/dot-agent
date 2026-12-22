# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Removal
      # The local profile: whether it may be deleted, and deleting it.
      #
      # It is renamed twice, to hidden names beside itself. First it is set
      # aside and compared once more there, where nothing that knows the profile
      # by its path can still change it; a run stopped then leaves a whole
      # profile, which the next removal puts back. Then it is named for
      # deletion, so a run stopped while deleting never leaves half a profile
      # where every command looks; the next removal finishes that one.
      class Profile
        # @param path [String] a profile
        # @return [String] what it is called while it is compared for the last time
        def self.aside(path) = File.join(File.dirname(path), ".#{File.basename(path)}.dot-agent-checking")

        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param runner [Sources::Runner]
        def initialize(paths:, reporter:, runner:)
          @paths = paths
          @reporter = reporter
          @runner = runner
        end

        # @return [String]
        def path = File.expand_path(paths.profile)

        # @return [String, nil] where the profile's repository really is, when the profile is a link to it
        def checkout = (File.realpath(path) if File.symlink?(path))

        # @param offline [Boolean] do not contact the remote
        # @return [SavedWork::Found] what goes with it; no old configurations when the profile is a link,
        #   since its checkout stays
        # @raise [ConfigError] when there is no profile, it is no profile, something else lives in it, or
        #   it holds work its remote does not
        def check!(offline: false)
          raise ConfigError, "#{path} holds #{resident}, so it is not removed" if resident

          Sources.new(paths:, reporter:, runner:).profile!
          found = inspect_at(path, offline:)
          checkout ? found.with(backups: []) : found
        end

        # @return [Boolean] whether an earlier run was stopped while it deleted the profile
        def half_removed? = !File.exist?(path) && !File.symlink?(path) && File.directory?(doomed) && !File.symlink?(doomed)

        # @return [Boolean] whether an earlier run was stopped between setting the profile aside and deleting it
        # @raise [ConfigError] when there is another profile in its place by now
        def set_aside?
          return false unless File.directory?(aside) && !File.symlink?(aside)
          return true unless File.exist?(path) || File.symlink?(path)

          raise ConfigError, "#{aside} is a profile that a stopped run set aside, and there is another at #{path}. " \
                             "Look at the first, then move or delete it"
        end

        # @param dry_run [Boolean]
        # @return [void]
        def put_back(dry_run:)
          return reporter.note("dry run: an earlier run was stopped and left the profile as #{aside}; without -n it is put back first") if dry_run

          File.rename(aside, path)
          reporter.note("put the profile back, which an earlier run had set aside")
        end

        # @param dry_run [Boolean]
        # @return [void]
        def finish(dry_run:)
          return reporter.note("dry run: would finish removing the profile, which an earlier run began") if dry_run

          erase
          reporter.ok("finished removing the profile")
        end

        # Deletes it after the block, or puts it back when it changed, or the block failed.
        #
        # @param seen [SavedWork::Found] what the person was shown, and origin was asked about
        # @yield removes everything else
        # @return [void]
        # @raise [ConfigError] when it changed; nothing was removed then
        # @raise [Error] when it cannot be deleted
        def delete(seen, &)
          return unlink(&) if File.symlink?(path)

          erase if File.exist?(doomed) || File.symlink?(doomed)
          while_aside do
            unchanged!(seen, inspect_at(aside, offline: true))
            yield
            # Whatever was running in the profile could still write there.
            done = "everything but the profile was removed, and it is kept"
            unchanged!(seen, inspect_at(aside, offline: true, done:), done:)
          end
          erase
          reporter.ok("removed the profile #{path}")
        rescue SystemCallError => e
          raise Error, "could not remove the profile: #{e.message}. Fix that and run it again"
        end

        # @param seen [SavedWork::Found]
        # @param now [SavedWork::Found]
        # @param done [String] what has happened so far, for the refusal
        # @return [void]
        # @raise [ConfigError] when there is something the person was not shown, or origin was not asked about
        def unchanged!(seen, now, done: "nothing was removed")
          fresh = (now.backups - seen.backups) + (now.tags - seen.tags).map { it.split("\t").last }
          raise ConfigError, "#{done}: #{fresh.join(", ")} was made since the list was shown; run it again" if fresh.any?
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [Sources::Runner]
        attr_reader :runner

        # @return [String] what the profile is called while it is compared for the last time
        def aside = self.class.aside(path)

        # @param directory [String] the profile, or where it is set aside
        # @param offline [Boolean]
        # @param done [String] what has happened so far, for the refusal
        # @return [SavedWork::Found]
        # @raise [ConfigError] naming the profile by its usual path
        def inspect_at(directory, offline:, done: "nothing was removed")
          SavedWork.new(directory:, scratch: SafePath.scratch_beside(path), runner:).check!(offline:)
        rescue ConfigError => e
          raise ConfigError, "#{done}: #{e.message.gsub(directory, path)}"
        end

        # @yield with the profile set aside; it is named for deletion after that, and put back on anything raised,
        #   or, when something else has taken its place, left where it is, which is said
        # @return [void]
        def while_aside
          File.rename(path, aside)
          yield
          File.rename(aside, doomed)
        ensure
          return_from_aside if File.directory?(aside)
        end

        # @return [void]
        def return_from_aside
          return File.rename(aside, path) unless File.exist?(path) || File.symlink?(path)

          reporter.warn("your profile is now at #{aside}: something else was made at #{path} meanwhile. Move that away, and rename it back")
        end

        # @return [String] what the profile is called while it is being deleted
        def doomed = File.join(File.dirname(path), ".#{File.basename(path)}.dot-agent-removing")

        # A profile is a folder of its own. One given with `--profile` could
        # be anything, and deleting it must take nothing else along.
        #
        # @return [String, nil] a directory dota uses that is the profile, or in it
        def resident
          return unless File.directory?(path)

          real = File.realpath(path)
          [paths.home, paths.agents, paths.claude, paths.codex, paths.config_home, paths.work].find do |directory|
            File.exist?(directory) && "#{File.realpath(directory)}/".start_with?("#{real}/")
          end
        end

        # @yield removes everything else
        # @return [void]
        def unlink
          kept = checkout
          yield
          File.delete(path)
          reporter.ok("removed the link #{path}; #{kept} is kept")
        end

        # @return [void]
        def erase = FileUtils.rm_r(doomed)
      end
    end
  end
end
