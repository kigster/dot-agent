# frozen_string_literal: true

require "digest"
require "fileutils"

module Dot
  module Agent
    class Removal
      # What a new clone of the profile would hold at one commit, without
      # writing it out: a filter in the person's own git configuration may
      # decrypt files, and their text must not reach a second place on disk.
      #
      # The scratch repository has none of the profile's own git configuration,
      # which goes with the profile. It borrows the profile's objects, and holds
      # no file but the `.gitattributes` ones, which git reads from disk.
      class FreshClone
        # One file of the commit.
        Entry = Data.define(:mode, :sha, :path) do
          # @return [Boolean]
          def link? = mode == "120000"

          # @return [Boolean] whether it is a file or a symbolic link, not a commit of another repository
          def blob? = mode != "160000"
        end

        # @return [Regexp] what git puts in place of `$Id$` in a file with the `ident` attribute
        IDENT = /\$Id: \h{40,64} \$/n

        # With it git-lfs does not look for a file's text, and git gives its pointer. The scratch repository's
        # origin is this machine, so what git-lfs found would prove nothing about the real one.
        #
        # @return [Hash{String => String}]
        POINTERS = { "GIT_LFS_SKIP_SMUDGE" => "1" }.freeze

        # @return [Integer] how much of a file is read at a time
        CHUNK = 1 << 20

        # @param directory [String] the profile
        # @param commit [String]
        # @param scratch [String] where the repository goes; only its owner may look in, and it is gone afterwards
        # @param runner [Sources::Runner]
        # @yieldparam clone [FreshClone]
        # @return [Object] what the block returns
        # @raise [ConfigError] when git cannot read the commit
        def self.open(directory:, commit:, scratch:, runner:)
          Dir.mkdir(scratch, 0o700)
          ProfileGit.new(directory:, runner:)
                    .read("clone", "--quiet", "--shared", "--no-checkout", "--template=", "-c", "core.hooksPath=#{File::NULL}",
                          File.realpath(directory), scratch, what: "copy")
          yield new(git: ProfileGit.new(directory: scratch, runner:), commit:)
        ensure
          FileUtils.rm_rf(scratch)
        end

        # A name as macOS compares it: neither case nor the spelling of an accent tells two files apart.
        #
        # @param path [String]
        # @return [String]
        def self.key(path)
          name = path.dup.force_encoding(Encoding::UTF_8)
          name.valid_encoding? ? name.unicode_normalize(:nfc).downcase(:fold) : name.b
        end

        # @param git [ProfileGit] the scratch repository
        # @param commit [String]
        def initialize(git:, commit:)
          @git = git
          @commit = commit
          entries = git.read("ls-tree", "-r", "-z", commit).b.split("\0".b).map { entry(it) }.select(&:blob?)
          @entries = entries.group_by { key(it.path) }
          attributes = entries.map(&:path).select { File.basename(it) == ".gitattributes" }
          git.read("checkout", "--quiet", commit, "--", *attributes.map { ":(top,literal)#{it}" }) if attributes.any?
        end

        # Names are compared as macOS compares them: a file whose name differs
        # in case or in how its accents are spelled still has its text there.
        #
        # @param relative [String] a path in the profile
        # @param path [String] the file or link on disk
        # @return [Boolean] whether the clone has all that is in it
        def gives_back?(relative, path)
          stat = File.lstat(path)
          return false unless stat.symlink? || stat.file?

          entries.fetch(key(relative), []).any? { stat.symlink? ? same_link?(it, path) : same_file?(it, path) }
        end

        private

        # @return [ProfileGit]
        attr_reader :git

        # @return [String]
        attr_reader :commit

        # @return [Hash{String => Array<Entry>}] by {#key}
        attr_reader :entries

        # @param line [String] of `git ls-tree -z`
        # @return [Entry]
        def entry(line)
          about, path = line.split("\t", 2)
          mode, _type, sha = about.split
          Entry.new(mode:, sha:, path: path.force_encoding(Encoding::UTF_8))
        end

        # @param path [String]
        # @return [String]
        def key(path) = self.class.key(path)

        # @param entry [Entry]
        # @param path [String]
        # @return [Boolean]
        def same_link?(entry, path)
          target = File.readlink(path).b
          entry.link? && digest(entry, target.bytesize) { it << target } == entry.sha
        end

        # Its bytes are the ones committed, or those git would make of them.
        #
        # @param entry [Entry]
        # @param path [String]
        # @return [Boolean]
        def same_file?(entry, path)
          digest(entry, File.size(path)) { |sum| File.open(path, "rb") { |io| sum << io.read(CHUNK) until io.eof? } } == entry.sha ||
            (!entry.link? && text(File.binread(path)) == text(git.read("cat-file", "--filters", "#{commit}:#{entry.path}", env: POINTERS).b))
        end

        # @param entry [Entry]
        # @param size [Integer]
        # @yieldparam sum [Digest::Base] to add the bytes to
        # @return [String] the name git gives a file of these bytes
        def digest(entry, size)
          sum = (entry.sha.size == 40 ? Digest::SHA1 : Digest::SHA256).new
          sum << "blob #{size}\0"
          yield sum
          sum.hexdigest
        end

        # Line endings and an expanded `$Id$` are git's own doing, and losing them loses nothing.
        #
        # @param body [String]
        # @return [String]
        def text(body) = body.include?("\0") ? body : body.gsub("\r\n", "\n").gsub(IDENT, "$Id$")
      end
    end
  end
end
