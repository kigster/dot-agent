# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Copier
      # A recursive copy that resolves every symlink on the way in, the Ruby
      # form of `cp -RL`. The sources build makes skills/ out of links into
      # .sources/, and a copy of those links would point back at a work dir
      # ~/.agents is meant to stop depending on.
      #
      # `.git` is left out at every depth: a source's repository metadata is
      # not part of a skill, and {SafePath.tree!} never checked what is in it.
      #
      # The copy lands under a hidden scratch name beside its destination and
      # is renamed into place only when complete, so a copy that fails halfway
      # leaves the earlier one, or nothing, never a part that an agent loads.
      # The earlier one is renamed out of the way before it is deleted: half of
      # it left by a run that was killed would pass for a copy somebody edited.
      module Tree
        module_function

        # @param from [String] a file, a directory, or a link to either
        # @param to [String] where its resolved contents land, replacing what is there
        # @return [void]
        # @raise [Error] when something cannot be read, a dangling link most often
        def copy(from, to)
          FileUtils.mkdir_p(File.dirname(to))
          scratch = SafePath.scratch_beside(to)
          copy_resolved(from, scratch)
          replaced = Leftovers.aside(scratch)
          File.rename(to, replaced) if File.exist?(to) || File.symlink?(to)
          File.rename(scratch, to)
          scratch = nil
          FileUtils.rm_rf(replaced)
        rescue SystemCallError => e
          raise Error, "could not copy #{from}: #{e.message}"
        ensure
          # Interrupt included: a scratch left here would sit in a folder
          # linked into ~/.claude.
          FileUtils.rm_rf(scratch) if scratch
        end

        # @param from [String]
        # @param to [String]
        # @return [void]
        def copy_resolved(from, to)
          return copy_file(from, to) unless File.directory?(from)

          FileUtils.mkdir_p(to)
          (Dir.children(from) - [".git"]).each { copy_resolved(File.join(from, it), File.join(to, it)) }
        end

        # The mode is set from the resolved file, so a script reached through a
        # link stays executable without inheriting the link's own permissions.
        #
        # @param from [String]
        # @param to [String]
        # @return [void]
        def copy_file(from, to)
          FileUtils.mkdir_p(File.dirname(to))
          FileUtils.cp(from, to)
          File.chmod(File.stat(from).mode & 0o7777, to)
        end
        private_class_method :copy_resolved, :copy_file
      end
    end
  end
end
