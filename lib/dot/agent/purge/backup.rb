# frozen_string_literal: true

require "fileutils"
require "shellwords"

module Dot
  module Agent
    class Purge
      # A copy of everything a purge removes, made and compared before anything
      # is deleted. Links are kept as links, so a restored one leads where it did.
      class Backup
        # @return [String] the folder in the work directory all backups are in
        FOLDER = "purge-backup"

        # @return [String] the file in a backup that says how to restore it
        RESTORE = "RESTORE.txt"

        # @return [String] how the script begins
        HEAD = <<~SH.freeze
          # Puts back what `dota local purge` removed. Run it with: sh #{RESTORE}
          # Nothing is written over: move a skill of the same name away first, and run it again.
          failed=0
          put() {
            if [ -e "$2" ] || [ -L "$2" ]; then
              echo "not restored: $2 is there already. Move it away and run this again" >&2
              failed=1
            else
              mkdir -p "$(dirname "$2")" && cp -RPp "$1" "$2" || failed=1
            fi
          }
        SH

        # @param paths [Paths]
        # @param plans [Array<Plan>]
        # @param now [Time]
        # @return [Backup] a complete one
        # @raise [Error] when anything in it is missing or differs; what was copied so far is removed
        def self.create(paths:, plans:, now: Time.now)
          backup = new(directory: free(SafePath.child!(paths.work, FOLDER), now), plans:, home: paths.home)
          backup.tap(&:write)
        end

        # @param folder [String]
        # @param now [Time]
        # @return [String] a name in it nothing has
        def self.free(folder, now)
          name = now.strftime("%Y-%m-%dT%H%M%S")
          ["", *(2..).lazy.map { "-#{it}" }.first(1000)].map { File.join(folder, "#{name}#{it}") }.find { !File.exist?(it) && !File.symlink?(it) }
        end
        private_class_method :free

        # @param directory [String]
        # @param plans [Array<Plan>]
        # @param home [String]
        def initialize(directory:, plans:, home:)
          @directory = directory
          @plans = plans
          @home = home
        end

        # @return [String]
        attr_reader :directory

        # @return [void]
        # @raise [Error]
        def write
          FileUtils.mkdir_p(File.dirname(directory))
          Dir.mkdir(directory, 0o700)
          complete = false
          plans.each { |plan| plan.entries.each { copy(it, File.join(directory, plan.home.label, it.relative)) } }
          File.write(File.join(directory, RESTORE), script)
          complete = true
        rescue SystemCallError, ArgumentError => e
          raise Error, "the backup failed, so nothing was removed: #{e.message}"
        ensure
          FileUtils.rm_rf(directory) if complete == false
        end

        # What is there again by the time it runs is kept and named, since
        # `dota install` may have put its own in the same place.
        #
        # @return [String] a shell script that puts everything back
        def script
          copies = plans.flat_map { |plan| plan.entries.map { ["put", File.join(directory, plan.home.label, it.relative), it.path].shelljoin } }
          commands = plans.flat_map(&:plugins).map { "#{it.reinstall.shelljoin} || failed=1" }
          [HEAD, *copies, *commands, "exit $failed"].join("\n") << "\n"
        end

        private

        # @return [Array<Plan>]
        attr_reader :plans

        # @return [String]
        attr_reader :home

        # @param entry [Entry]
        # @param to [String]
        # @return [void]
        # @raise [Error] when the copy is not what was listed
        def copy(entry, to)
          FileUtils.mkdir_p(File.dirname(to))
          FileUtils.cp_r(entry.path, to, preserve: true, dereference_root: false)
          raise Error, "the backup failed, so nothing was removed: #{entry.path} changed, or its copy differs" unless entry.same_as?(to)
        end
      end
    end
  end
end
