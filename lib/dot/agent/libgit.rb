# frozen_string_literal: true

module Dot
  module Agent
    # Answers questions about a repository inside this process, through libgit2
    # (the rugged gem). Starting git costs 6 to 10 ms a question, and a command
    # asks dozens; here an answer takes a fraction of one.
    #
    # git itself stays the fallback: every question is asked with a block that
    # runs git, and the block answers when rugged is not installed, raises, or
    # is {Unsure}, for a case the two may see differently.
    #
    # Only questions, and only those whose answer is in the repository. What
    # depends on the person's own setup is always left to git: reaching
    # `origin` (keys, credential helpers), a commit (signing, hooks), and
    # whether a file changed (filters such as git-lfs).
    #
    # @example
    #   Libgit.new(directory).head { git("rev-parse", "HEAD") }
    class Libgit
      # Raised by a question to have git answer it.
      class Unsure < StandardError; end

      # @return [Regexp] what git accepts in HEAD; libgit2 opens a repository with anything there
      HEAD = %r{\A(ref: refs/\S.*|\h{40}|\h{64})\n?\z}

      # @return [String] where the names of branches begin
      BRANCHES = "refs/heads/"

      class << self
        # Whether rugged may be installed when it is missing. Only the CLI
        # says so, and not in a dry run.
        #
        # @return [Boolean]
        attr_accessor :install

        # @return [Boolean] whether rugged is there; found out once, at the first question
        def available?
          @available = Loader.new(memo: Paths.default.rugged_memo, install:).call if @available.nil?
          @available
        end

        # Has git answer everything, or lets rugged be looked for again.
        #
        # @param available [Boolean, nil]
        # @return [void]
        attr_writer :available
      end

      # @param directory [String] a directory with a repository of its own
      def initialize(directory)
        @directory = directory
      end

      # The commit that is checked out. It is read, so that one that is
      # missing or damaged is git's to report.
      #
      # @yieldreturn [String, nil] git's answer
      # @return [String, nil] nil when there is no commit yet
      def head(&git) = ask(git) { |repository| repository.head_unborn? ? nil : repository.head.target.oid }

      # @yieldreturn [String, nil] git's answer
      # @return [String, nil] the short name of the branch that is checked out; nil on a detached HEAD
      def branch(&git)
        ask(git) do |repository|
          file = File.join(repository.path, "HEAD")
          # As old gits made it. libgit2 takes it for a detached one.
          raise Unsure if File.symlink?(file)
          next if repository.head_detached?

          text = File.read(file)
          text[/\Aref: #{BRANCHES}(.+)\n?\z/o, 1] || raise(Unsure)
        end
      end

      # @param name [String] a full name, such as `refs/remotes/origin/main`
      # @yieldreturn [String, nil] git's answer
      # @return [String, nil] the commit it names; nil when there is no such reference
      def reference(name, &git)
        ask(git) { |repository| repository.references.exist?(name) ? commit(repository, name) : nil }
      end

      # @yieldreturn [String, nil] git's answer
      # @return [String, nil] the commit of the branch the checked-out one follows
      def upstream(&git)
        ask(git) do |repository|
          raise Unsure if repository.head_unborn? || repository.head_detached? || follows_several?(repository)

          repository.branches[repository.head.name]&.upstream&.target_id
        end
      end

      # @param revision [String]
      # @yieldreturn [String, nil] git's answer
      # @return [String, nil] the whole name of the commit; nil when it is not here
      def commit_named(revision, &git)
        ask(git) { |repository| commit(repository, revision) if repository.rev_parse(revision) }
      end

      # @param older [String]
      # @param newer [String]
      # @yieldreturn [Boolean] git's answer
      # @return [Boolean] whether newer is older, or has it in its history
      def ancestor?(older, newer, &git)
        ask(git) do |repository|
          first, last = [older, newer].map { commit(repository, it) }
          first == last || repository.descendant_of?(last, first)
        end
      end

      # @param one [String]
      # @param other [String]
      # @yieldreturn [String, nil] git's answer
      # @return [String, nil] the last commit both have
      def merge_base(one, other, &git)
        ask(git) do |repository|
          bases = repository.merge_bases(commit(repository, one), commit(repository, other))
          bases.size > 1 ? raise(Unsure) : bases.first
        end
      end

      # @param from [String] a revision
      # @param without [String] a revision, or a pattern of references when it holds `*`
      # @yieldreturn [Integer] git's answer
      # @return [Integer] how many commits `from` reaches and `without` does not
      def count(from, without:, &git)
        ask(git) do |repository|
          walker = Rugged::Walker.new(repository)
          walker.push(commit(repository, from))
          hidden = without.include?("*") ? repository.references.each(without).map { commit(repository, it.name) } : [commit(repository, without)]
          hidden.each { |name| walker.hide(name) }
          walker.count
        end
      end

      # @yieldreturn [Array<String>] git's answer
      # @return [Array<String>] a line per tag: the object it names, a tab, its full name
      def tags(&git)
        ask(git) do |repository|
          repository.references.each("refs/tags/*").map { |tag| tag.type == :direct ? "#{tag.target_id}\t#{tag.name}" : raise(Unsure) }.sort_by { it.split("\t").last.b }
        end
      end

      # A remote may also come from the person's own configuration, so git is asked when there is none here.
      #
      # @param name [String]
      # @yieldreturn [Boolean] git's answer
      # @return [Boolean] whether there is a remote of that name
      def remote?(name, &git) = ask(git) { |repository| repository.remotes[name] ? true : raise(Unsure) }

      # @yieldreturn [Array<String>] git's answer
      # @return [Array<String>] the paths a merge left in conflict
      def conflicts(&git)
        ask(git) do |repository|
          repository.index.conflicts.flat_map { |conflict| conflict.values_at(:ancestor, :ours, :theirs).compact.map { it[:path] } }.uniq
        end
      end

      # @yieldreturn [Array<String>] git's answer
      # @return [Array<String>] the paths that are links to another repository
      def links(&git) = ask(git) { |repository| repository.index.select { it[:mode] == 0o160000 }.map { it[:path] } }

      # @yieldreturn [Array(String, String)] git's answer
      # @return [Array(String, String)] the working tree git would use here, and where that repository is kept
      def place(&git)
        ask(git) do
          found = Rugged::Repository.discover(directory)
          raise Unsure unless File.read(File.join(found.path, "HEAD")).match?(HEAD)

          [found.workdir || raise(Unsure), found.path].map { it.chomp("/") }
        end
      end

      private

      # @return [String]
      attr_reader :directory

      # The repository is opened for each question, which takes 0.2 ms: git
      # may have changed it since the last one.
      #
      # @param fallback [Proc] runs git
      # @yieldparam repository [Rugged::Repository]
      # @return [Object] what the block returns, or git's answer
      def ask(fallback)
        raise Unsure unless self.class.available?

        yield Rugged::Repository.new(directory)
      rescue Unsure, SystemCallError, *errors
        fallback.call
      end

      # Ruby asks this about every exception that passes, a Ctrl-C while
      # rugged is being installed included, so it must not look for rugged.
      #
      # @return [Array<Class>] what rugged raises
      def errors = defined?(Rugged::Error) ? [Rugged::Error, TypeError, ArgumentError, IOError] : []

      # @param repository [Rugged::Repository]
      # @return [Boolean] whether the branch checked out is set to follow more than one
      def follows_several?(repository)
        name = "branch.#{repository.head.name.delete_prefix(BRANCHES)}.merge"
        repository.config.get_all(name).to_a.size > 1
      end

      # @param repository [Rugged::Repository]
      # @param revision [String]
      # @return [String] the commit it names, through a tag if need be
      def commit(repository, revision) = repository.rev_parse_oid("#{revision}^{commit}")
    end
  end
end
