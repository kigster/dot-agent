# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"

module Dot
  module Agent
    # The checks every path built from configuration passes before anything
    # reads, writes or deletes through it. A source's name, `path:` and
    # `local:` become directories under staging, the profile and skills/;
    # without these a name of `../..` or a symlink planted in staging would
    # point a wipe or a prune at somebody else's files.
    #
    # @example
    #   Dot::Agent::SafePath.child!("/work/.sources", "superpowers") #=> "/work/.sources/superpowers"
    #   Dot::Agent::SafePath.child!("/work/.sources", "../home")     # raises ConfigError
    module SafePath
      # @return [Regexp] a character no relative path in a configuration needs
      UNSAFE = /[\\\x00-\x1f]/

      module_function

      # @param value [Object] what the configuration says
      # @return [String] value, when it is a relative path that stays below
      #   wherever it is joined: no leading slash, no `.` or `..`, no empty part
      # @raise [ConfigError] for anything else
      def relative!(value)
        raise ConfigError, "#{value.inspect} is not a relative path inside its directory" unless relative?(value)

        value
      end

      # @param value [Object]
      # @return [Boolean] whether {#relative!} accepts it
      def relative?(value)
        value.is_a?(String) && !value.empty? && !value.match?(UNSAFE) &&
          !value.split("/", -1).intersect?(["", ".", ".."])
      end

      # @param value [Object]
      # @return [Boolean] whether value is one path component: no slash, not `.` or `..`
      def name?(value) = relative?(value) && !value.include?("/")

      # Joins `relative` under `root` one component at a time, refusing a
      # symlink at the root or at any step, so the result is where the
      # configuration says and nowhere a link redirects it.
      #
      # @param root [String]
      # @param relative [String]
      # @return [String] the joined path
      # @raise [ConfigError] for an unsafe relative path or a link on the way
      def child!(root, relative)
        reject_link!(root)
        relative!(relative).split("/").reduce(root) { |dir, name| reject_link!(File.join(dir, name)) }
      end

      # @param path [String]
      # @return [String] path, when it is not a symlink
      # @raise [ConfigError] when it is
      def reject_link!(path)
        raise ConfigError, "#{path} is a symbolic link; dot-agent does not follow links here" if File.symlink?(path)

        path
      end

      # A path as the filesystem spells it, whether or not it exists yet. A
      # directory is spelled the same before the run that creates it and after,
      # which a plain `realpath` cannot do.
      #
      # @param path [String]
      # @return [String] path, with every link in the part that exists resolved
      def real(path)
        File.realpath(path)
      rescue SystemCallError
        parent = File.dirname(path)
        parent == path ? path : File.join(real(parent), File.basename(path))
      end

      # Content read from a source must not reach outside it. The root is a
      # real directory (or file), and every symlink under it leads somewhere
      # under it: a repository's own internal links are fine, a link to
      # `~/.ssh` or `/` is not, since the copy into ~/.agents resolves links.
      #
      # Links are judged by where they really lead, as the copy will follow
      # them: a `..` after an earlier link climbs from that link's target, not
      # from its name. The walk follows a link to a folder, as the copy does,
      # and refuses one that leads back to a folder it came through, which
      # would send the copy round without end. A link that leads nowhere is
      # refused too: the copy could not read it. A `.git` directory is git's,
      # never installed, and not walked.
      #
      # @param root [String]
      # @return [void]
      # @raise [ConfigError] when root is missing or a link, or anything under
      #   it leads outside it, nowhere, or round in a loop
      def tree!(root)
        reject_link!(root)
        return if File.file?(root)
        raise ConfigError, "#{root} is missing, or not a file or directory" unless File.directory?(root)

        base = File.realpath(root)
        walk!(root, base, root, [base])
      end

      # @param root [String] as the configuration names it, for messages
      # @param base [String] root's real path
      # @param dir [String] the folder being walked, reached from root
      # @param chain [Array<String>] the real paths of every folder on the way here
      # @return [void]
      # @raise [ConfigError]
      def walk!(root, base, dir, chain)
        (Dir.children(dir) - [".git"]).each do |name|
          path = File.join(dir, name)
          real = File.symlink?(path) ? resolve_link!(root, base, path) : path
          next if File.file?(real)
          raise ConfigError, "#{path} is not a file or directory" unless File.directory?(real)

          real = File.realpath(real)
          raise ConfigError, "#{path} links to #{File.readlink(path)}, a folder that holds it" if chain.include?(real)

          walk!(root, base, path, chain + [real])
        end
      end

      # @param root [String]
      # @param base [String] root's real path
      # @param link [String] a symlink under root
      # @return [String] where the link really leads, inside root
      # @raise [ConfigError] when it leads outside root, nowhere, or round in a loop
      def resolve_link!(root, base, link)
        target = File.realpath(link)
        return target if target.start_with?("#{base}/")

        raise ConfigError, "#{link} links to #{File.readlink(link)}, outside #{root}"
      rescue Errno::ENOENT, Errno::ENOTDIR
        raise ConfigError, "#{link} links to #{File.readlink(link)}, which leads nowhere"
      rescue Errno::ELOOP
        raise ConfigError, "#{link} links to #{File.readlink(link)}, which loops"
      end

      # @param path [String]
      # @return [Boolean] whether path is a real file, or a real folder of
      #   real files and folders with no `.git` anywhere: something a copy
      #   could have written, with nothing {.content_fingerprint} skips
      def plain_tree?(path)
        return false if File.symlink?(path)
        return true if File.file?(path)
        return false unless File.directory?(path)

        children = Dir.children(path)
        !children.include?(".git") && children.all? { plain_tree?(File.join(path, it)) }
      end

      # A hidden name beside path for a copy or write to land under before it
      # is renamed into place, or for a folder to be deleted under. It carries
      # this process's pid, so {.sweep} can tell a scratch a killed run left
      # from one in use. What is there for the same path is swept first.
      #
      # @param path [String]
      # @return [String]
      def scratch_beside(path)
        prefix = ".#{File.basename(path)}.dot-agent-"
        sweep(File.dirname(path)) { it.start_with?(prefix) }
        File.join(File.dirname(path), "#{prefix}#{Process.pid}")
      end

      # Removes the scratch files and folders directly in dir whose run is over.
      #
      # @param dir [String]
      # @yieldparam name [String] narrows it to some names; all of them without a block
      # @return [void]
      def sweep(dir)
        return if File.symlink?(dir) || !File.directory?(dir)

        stale = Dir.children(dir).select do |name|
          pid = name[/\A\..+\.dot-agent-(\d+)(?:-replaced)?\z/, 1]
          pid && (!block_given? || yield(name)) && !running?(pid.to_i)
        end
        FileUtils.rm_rf(stale.map { File.join(dir, it) })
      end

      # @param pid [Integer]
      # @return [Boolean] whether another process has that pid; this one's own scratch is never in use twice
      def running?(pid)
        return false if pid == Process.pid

        Process.kill(0, pid)
        true
      rescue Errno::EPERM
        true
      rescue Errno::ESRCH, RangeError
        false
      end

      # Writes text beside path under a hidden name and renames it into place,
      # so a reader sees the old file or the new one, never a partial write.
      #
      # @param path [String]
      # @param text [String]
      # @param mode [Integer, nil] the file's permissions, never wider even while it is written; nil takes the umask's
      # @return [void]
      def write_atomically(path, text, mode: nil)
        scratch = scratch_beside(path)
        File.write(scratch, text, perm: mode || 0o666)
        File.chmod(mode, scratch) if mode
        File.rename(scratch, path)
        scratch = nil
      ensure
        File.delete(scratch) if scratch && File.exist?(scratch)
      end

      # What a path holds, as one string that changes whenever a name, a
      # file's bytes or a link's target under it does.
      #
      # @param path [String]
      # @param skip [Array<String>] names to leave out, at every depth
      # @return [String, nil] nil when nothing is there
      def fingerprint(path, skip: [])
        return "link:#{File.readlink(path)}" if File.symlink?(path)
        return "file:#{Digest::SHA256.file(path).hexdigest}" if File.file?(path)
        return unless File.directory?(path)

        entries = (Dir.children(path) - skip).sort.map { [it, fingerprint(File.join(path, it), skip:)] }
        "dir:#{Digest::SHA256.hexdigest(JSON.generate(entries))}"
      end

      # What a copy of path would hold: the same as {.fingerprint} for a tree
      # of real files, but following every link and leaving out `.git`, the
      # way {Copier::Tree.copy} does. So a source reached through links and
      # its copy in ~/.agents compare equal exactly when the copy is current.
      #
      # @param path [String]
      # @return [String, nil] nil for a dangling link or a missing path
      def content_fingerprint(path)
        return "file:#{Digest::SHA256.file(path).hexdigest}" if File.file?(path)
        return unless File.directory?(path)

        entries = (Dir.children(path) - [".git"]).sort.map { [it, content_fingerprint(File.join(path, it))] }
        "dir:#{Digest::SHA256.hexdigest(JSON.generate(entries))}"
      end
    end
  end
end
