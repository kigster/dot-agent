# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    # What a killed run leaves in a folder dota writes to: a half-made copy
    # under a hidden working name ({SafePath.scratch_beside}), or the old copy
    # it had set aside, under the same name with `-replaced` at the end.
    module Leftovers
      # @return [Regexp] a working name: of a copy, or of a fetch in staging
      NAME = /\A\.(?:(?<item>.+)\.dot-agent-(?<pid>\d+)(?<replaced>-replaced)?|fetch-\d+-(?<pid>\d+)-.+)\z/

      module_function

      # @param scratch [String] a name from {SafePath.scratch_beside}
      # @return [String] where the copy it is about to replace waits, until that is done
      def aside(scratch) = "#{scratch}-replaced"

      # Puts back a copy that was set aside when nothing took its place, then
      # removes every other leftover. Those of a run still going stay as they are.
      #
      # @param dir [String]
      # @return [void]
      def settle(dir)
        return if File.symlink?(dir) || !File.directory?(dir)

        found = Dir.children(dir).filter_map { NAME.match(it) }.reject { running?(it[:pid].to_i) }
        found.each { put_back(dir, it) if it[:replaced] }
        FileUtils.rm_rf(found.map { File.join(dir, it[0]) })
      end

      # @param dir [String]
      # @param match [MatchData] of a copy set aside
      # @return [void]
      def put_back(dir, match)
        home = File.join(dir, match[:item])
        File.rename(File.join(dir, match[0]), home) unless File.exist?(home) || File.symlink?(home)
      end

      # @param pid [Integer]
      # @return [Boolean] whether another process has that pid, and may still be working
      def running?(pid)
        return false if pid == Process.pid

        Process.kill(0, pid)
        true
      rescue Errno::EPERM
        true
      rescue Errno::ESRCH, RangeError
        false
      end
      private_class_method :put_back, :running?
    end
  end
end
