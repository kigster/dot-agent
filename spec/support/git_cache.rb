# frozen_string_literal: true

require "digest"
require "fileutils"
require "tmpdir"

# Remembers what `git init` and `git clone` made, and copies that instead of
# running git again. The specs make the same few repositories thousands of
# times: a copy takes about 4 ms, `git init` 12 and `git clone` 34.
#
# A result is found by the digest of everything that goes into it: the
# arguments, the environment, and for a clone the state of the repository
# cloned. So the order of the examples does not matter, and a spec that
# changes a repository before cloning it gets a clone of its own.
#
# `GIT_CACHE=off just test` runs without it, to compare the times.
class GitCache
  # Stands for the path of the new repository in what is kept.
  HERE = "/dot-agent-spec-here"
  # Stands for the path of the repository that was cloned.
  SOURCE = "/dot-agent-spec-source"
  # What has no part in a clone: git's cache of file times, logs, and samples.
  UNRELATED = %r{\A(index|logs/|COMMIT_EDITMSG|FETCH_HEAD|ORIG_HEAD|gc\.|hooks/)}
  # Where a repository says where it came from, which a clone does not take over.
  ADDRESS = /^\s*url = .*$/

  class << self
    # @return [void]
    def enable! = @enabled = true

    # @return [void]
    def disable! = @enabled = false

    # @return [Boolean]
    def enabled? = @enabled

    # `git init` where no repository is yet.
    #
    # @param dir [String] the directory that becomes the repository
    # @param bare [Boolean]
    # @param key [Array] what else the result depends on
    # @yield runs git
    # @return [void]
    def init(dir, bare:, key:, &)
      git_dir = bare ? dir : File.join(dir, ".git")
      return yield if !enabled? || (File.exist?(git_dir) && !Dir.empty?(git_dir))

      replay(["init", bare, *key], git_dir, { HERE => dir }, &)
    end

    # `git clone` of a repository on this disk, to where nothing is yet.
    #
    # @param source [String]
    # @param dir [String]
    # @param key [Array]
    # @yield runs git
    # @return [void]
    def clone(source, dir, key:, &)
      git_dir = [File.join(source, ".git"), source].find { File.directory?(File.join(it, "objects")) }
      return yield if !enabled? || git_dir.nil? || File.exist?(dir) || File.exist?(File.join(git_dir, "objects/info/alternates"))

      replay(["clone", *key, state(git_dir)], dir, { SOURCE => source, HERE => dir }, &)
    end

    private

    # Runs the block the first time and keeps `target`; afterwards copies it.
    def replay(key, target, names)
      kept = File.join(root, Digest::SHA256.hexdigest(key.inspect))
      if File.directory?(kept)
        FileUtils.mkdir_p(File.dirname(target))
        FileUtils.rm_rf(target)
        FileUtils.cp_r(kept, target, preserve: true)
        rename(target, names)
      else
        yield
        FileUtils.cp_r(target, kept, preserve: true)
        rename(kept, names.invert)
      end
    end

    # Puts one path for another in the files where git keeps paths.
    def rename(target, names)
      %w[config .git/config logs/HEAD .git/logs/HEAD].map { File.join(target, it) }.select { File.file?(it) }.each do |path|
        text = File.binread(path)
        changed = names.sort_by { |from, _| -from.size }.reduce(text) { |all, (from, to)| all.gsub(from.b) { to.b } }
        File.binwrite(path, changed) unless changed == text
      end
    end

    # Objects are named after what they hold, so their names are enough.
    def state(git_dir)
      files = Dir.glob("**/*", File::FNM_DOTMATCH, base: git_dir).select { File.file?(File.join(git_dir, it)) }
      files.grep_v(UNRELATED).sort.map do |name|
        name.start_with?("objects/") ? name : "#{name}\0#{File.binread(File.join(git_dir, name)).gsub(ADDRESS, "")}"
      end.join("\0")
    end

    # A folder for this process, deleted when it ends. A forked copy leaves it.
    def root
      @root ||= Dir.mktmpdir("dot-agent-git-cache").tap do |dir|
        owner = Process.pid
        at_exit { FileUtils.rm_rf(dir) if Process.pid == owner }
      end
    end
  end

  ENV["GIT_CACHE"] == "off" ? disable! : enable!
end
