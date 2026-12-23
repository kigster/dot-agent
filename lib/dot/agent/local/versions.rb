# frozen_string_literal: true

require "tmpdir"

module Dot
  module Agent
    module Local
      # What the profile's files are in each commit and in git's index, and a
      # merge made of them. Only {#stage} changes anything a person sees.
      class Versions
        # @return [String] the mode git records for a file that is not executable
        PLAIN = "100644"

        # @return [Hash{String => String}] every other mode of a file => what the file is then
        ODD = { "100755" => "executable", "120000" => "a link", "160000" => "a repository" }.freeze

        # @param git [ProfileGit]
        def initialize(git)
          @git = git
        end

        # @param base [String, nil] a commit; nil for an empty one
        # @return [Array<String>] every file that HEAD has otherwise
        def changed_since(base)
          list = base ? ["diff", "--name-only", "--no-renames", "--no-ext-diff", "-z", base, "HEAD"] : %w[ls-tree -r --name-only -z HEAD]
          git.read(*list).split("\0")
        end

        # @param theirs [String] a commit
        # @return [Array<Array<String>>] each commit HEAD has and theirs does not, followed by its parents
        def commits_beyond(theirs) = git.read("rev-list", "--parents", "HEAD", "--not", theirs).lines.map(&:split)

        # Every file those commits touch, also one that a later commit put
        # back. A merge counts for what it has unlike every parent.
        #
        # @param commits [Array<String>]
        # @return [Array<String>]
        def touched_by(*commits)
          list = %w[diff-tree --stdin --no-commit-id -c --root -r --name-only --no-renames -z]
          git.read(*list, stdin: commits.map { "#{it}\n" }.join).split("\0").uniq
        end

        # @param commit [String]
        # @param path [String]
        # @return [String, nil] its mode and object there, `100644 <hash>`; nil when it is not there
        def entry(commit, path)
          mode, _type, object = git.read("ls-tree", "-z", commit, "--", path).split("\t").first.to_s.split
          "#{mode} #{object}" if object
        end

        # dota writes a file of mode 644 and never one in place of a link, so
        # anything else there is a person's.
        #
        # @param commit [String]
        # @param path [String]
        # @return [String, nil] what it is there; nil when it is a plain file, not executable, or not there at all
        def odd(commit, path) = ODD[entry(commit, path)&.split&.first]

        # @param path [String]
        # @return [String, nil] its mode and object in the index, as {#entry}
        def staged(path)
          mode, object, = git.read("ls-files", "-z", "--stage", "--", path).split("\t").first.to_s.split
          "#{mode} #{object}" if object
        end

        # A line that git's index holds of a file, and neither HEAD nor the
        # file itself does, is there and nowhere else: a pull that tells git
        # it has origin's version would drop it. What else the index holds is
        # kept in the file or in a commit.
        #
        # @param path [String]
        # @param here [String, nil] what the file holds
        # @param plain [Boolean] whether the file is a plain one
        # @return [Boolean] whether the index holds something of it that is nowhere else
        def staged_alone?(path, here, plain:)
          found = staged(path)
          return false if found.nil? || found == entry("HEAD", path)
          return true if plain && !found.start_with?("#{PLAIN} ")

          (blob(found).lines - here.to_s.lines - text("HEAD", path).to_s.lines).any?
        end

        # @param commit [String]
        # @param path [String]
        # @return [String, nil] what the file holds there; nil when it is not there, or is no file
        def text(commit, path)
          found = entry(commit, path)
          blob(found) if found&.start_with?("100")
        end

        # Tells git what a file is in the next commit. The file itself stays as it is.
        #
        # @param path [String]
        # @param entry [String, nil] as {#entry}; nil takes it out
        # @return [void]
        # @raise [ConfigError] when git cannot write its index
        def stage(path, entry)
          line = "#{entry || "0 #{"0" * git.head.size}"}\t#{path}\0"
          git.read("update-index", "-z", "--index-info", stdin: line, what: "stage #{path} in")
        end

        # Merges a commit into HEAD without touching the working tree, the index
        # or the branch.
        #
        # @param theirs [String] the commit, whose files the merge has
        # @param texts [Hash{String => String}] except for these
        # @param message [String]
        # @return [String] the new commit, which nothing names yet
        # @raise [ConfigError] when git cannot make it, for example because it does not know who you are
        def merge_beside(theirs, texts, message:)
          Dir.mktmpdir("dota-merge") do |scratch|
            env = { "GIT_INDEX_FILE" => File.join(scratch, "index") }
            git.read("read-tree", theirs, env:, what: "merge")
            texts.each do |path, text|
              object = git.read("hash-object", "-w", "--stdin", stdin: text, what: "merge").strip
              git.read("update-index", "--add", "--cacheinfo", "#{PLAIN},#{object},#{path}", env:, what: "merge")
            end
            tree = git.read("write-tree", env:, what: "merge").strip
            git.read("-c", "user.useConfigOnly=true", "commit-tree", tree, "-p", "HEAD", "-p", theirs, "-m", message, what: "merge").strip
          end
        end

        private

        # @return [ProfileGit]
        attr_reader :git

        # @param found [String] an entry, as {#entry}
        # @return [String] what its object holds
        def blob(found) = git.read("cat-file", "blob", found.split.last).dup.force_encoding(Encoding::UTF_8)
      end
    end
  end
end
