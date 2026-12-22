# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Removal
      # The local profile: whether it may be deleted, and deleting it.
      #
      # It is renamed to a hidden name beside itself first, so a run stopped
      # while deleting never leaves half a profile where every command looks;
      # the next removal finds the hidden one and finishes.
      class Profile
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
        # @return [Array<String>] the old configurations that go with it, which nothing else holds; none
        #   when the profile is a link, since its checkout stays
        # @raise [ConfigError] when there is no profile, it is no profile, something else lives in it, or
        #   it holds work its remote does not
        def check!(offline: false)
          raise ConfigError, "#{path} holds #{resident}, so it is not removed" if resident

          Sources.new(paths:, reporter:, runner:).profile!
          backups = SavedWork.new(directory: path, runner:).check!(offline:)
          checkout ? [] : backups.map { File.join(path, it) }
        end

        # @return [Boolean] whether an earlier run was stopped while it deleted the profile
        def half_removed? = !File.exist?(path) && !File.symlink?(path) && File.directory?(doomed) && !File.symlink?(doomed)

        # @param dry_run [Boolean]
        # @return [void]
        def finish(dry_run:)
          return reporter.note("dry run: would finish removing the profile, which an earlier run began") if dry_run

          erase
          reporter.ok("finished removing the profile")
        end

        # @return [void]
        # @raise [Error] when it cannot be deleted
        def delete
          return unlink if File.symlink?(path)

          erase if File.exist?(doomed) || File.symlink?(doomed)
          File.rename(path, doomed)
          erase
          reporter.ok("removed the profile #{path}")
        rescue SystemCallError => e
          raise Error, "could not remove the profile: #{e.message}. Fix that and run it again"
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [Sources::Runner]
        attr_reader :runner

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

        # @return [void]
        def unlink
          kept = checkout
          File.delete(path)
          reporter.ok("removed the link #{path}; #{kept} is kept")
        end

        # @return [void]
        def erase = FileUtils.rm_r(doomed)
      end
    end
  end
end
