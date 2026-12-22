# frozen_string_literal: true

require "digest"
require "fileutils"
require "find"
require_relative "clean_room"
require_relative "clock"

module Integration
  # The home directory of one machine: runs `dota` there, reads and writes its
  # files, and remembers the ones its user made, so that losing one is noticed.
  class Home
    # @return [String] the profile's place in a home
    PROFILE = ".config/dot-agent/profile"

    # @return [String]
    attr_reader :name

    # @param room [CleanRoom]
    # @param name [String] what the machine is called in the transcript
    # @param clock [Clock] the one every machine goes by
    def initialize(room:, name:, clock: Clock.new)
      @room = room
      @name = name
      @clock = clock
      @kept = {}
      FileUtils.mkdir_p([root, path("tmp")])
    end

    # @return [String]
    def root = room.path("homes/#{name}")

    # Only HOME moves: everything else dota finds from there, as it does for a user.
    #
    # @return [Hash{String => String}]
    def environment = { "HOME" => root, "TMPDIR" => path("tmp") }

    # @param words [Array<String>] a dota command
    # @param options [Hash] `status:` and `show:`, as {CleanRoom#run} takes them
    # @return [String] its output
    def dota(*words, **) = execute("dota", *words, env: clock.tick, **)

    # @param words [Array<String>] a dota command
    # @param answers [Array<Array(String, String)>] as {CleanRoom#converse} takes them
    # @return [String] what was on the screen
    def dota_at_terminal(*words, answers:)
      room.out.puts("\n[#{name}]")
      room.converse("dota", *words, answers:, env: environment.merge(clock.tick), chdir: root)
    end

    # @param words [Array<String>] any command
    # @param options [Hash] `status:` and `show:`, as {CleanRoom#run} takes them
    # @return [String] its output
    def run(*words, **) = execute(*words, env: {}, **)

    # @param words [Array<String>] a git command for the profile
    # @return [String] its output, without the last newline
    def git(*words) = run("git", "-C", path(PROFILE), *words).chomp

    # @param relative [String]
    # @return [String] a path in this home
    def path(relative) = File.join(root, relative)

    # @param relative [String]
    # @return [String] a path in the profile, relative to the home
    def profile(relative) = File.join(PROFILE, relative)

    # @param relative [String]
    # @return [String, nil] the bytes there, through a link; nil when there is no file
    def read(relative) = (File.binread(path(relative)) if File.file?(path(relative)))

    # @param relative [String]
    # @param bytes [String]
    # @return [void]
    def write(relative, bytes)
      FileUtils.mkdir_p(File.dirname(path(relative)))
      File.binwrite(path(relative), bytes)
    end

    # Declares a file to be its user's work. From here on every step fails that
    # loses it or changes a byte of it.
    #
    # @param relative [String]
    # @param bytes [String, nil] what to write there first; nil keeps what is there
    # @return [void]
    def keep(relative, bytes = nil)
      write(relative, bytes) if bytes
      kept[relative] = File.binread(path(relative))
    end

    # Says where a command put a file it moved out of its way.
    #
    # @param from [String]
    # @param to [String]
    # @return [void]
    def moved(from, to) = kept[to] = kept.delete(from)

    # @return [Array<String>] what became of each file of the user's that is not as they left it
    def lost
      kept.filter_map do |relative, bytes|
        next "#{relative} is gone" if File.symlink?(path(relative)) || !File.file?(path(relative))

        "#{relative} changed" unless File.binread(path(relative)) == bytes
      end
    end

    # Everything in this home. Left out is the inside of each source's `.git`,
    # which every `git pull` writes to, and the scratch directory.
    #
    # @param below [String] only this directory
    # @return [Hash{String => Array}] what each path is: its type, mode, and digest or target
    def snapshot(below = ".")
      top = File.expand_path(below, root)
      {}.tap do |entries|
        Find.find(top) do |found|
          relative = found.delete_prefix("#{top}/")
          Find.prune if found == path("tmp") || relative.match?(%r{/\.sources/[^/]+/\.git\z})
          entries[relative] = describe(found) unless found == top
        end
      end
    end

    # @param before [Hash{String => Array}] an earlier {#snapshot}
    # @return [Array<String>] what is different now
    def changes_since(before)
      now = snapshot
      (now.keys - before.keys).map { "added #{it}" } +
        (before.keys - now.keys).map { "removed #{it}" } +
        (now.keys & before.keys).reject { now[it] == before[it] }.map { "changed #{it}" }
    end

    private

    # @return [CleanRoom]
    attr_reader :room

    # @return [Clock]
    attr_reader :clock

    # @return [Hash{String => String}] the user's own files, and their bytes
    attr_reader :kept

    # @param words [Array<String>]
    # @param env [Hash{String => String}] added to {#environment}
    # @param options [Hash] `status:` and `show:`, as {CleanRoom#run} takes them
    # @return [String] its output
    def execute(*words, env:, **)
      room.out.puts("\n[#{name}]")
      room.run(*words, env: environment.merge(env), chdir: root, **)
    end

    # @param file [String]
    # @return [Array]
    def describe(file)
      stat = File.lstat(file)
      detail = if stat.symlink? then File.readlink(file)
               elsif stat.file? then Digest::SHA256.file(file).hexdigest
               end
      [stat.ftype, stat.mode.to_s(8), detail]
    end
  end
end
