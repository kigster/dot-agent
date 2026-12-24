# frozen_string_literal: true

module Dot
  module Agent
    # Whether git, run in a directory, would use that directory's own
    # repository. A `.git` that is empty or damaged sends git up to the next
    # one, often the home directory's, and a commit or a pull meant for the
    # profile or a source would land there.
    module OwnRepository
      module_function

      # @param directory [String]
      # @param runner [Sources::Runner] runs git
      # @param remedy [String] what to do about it, as a sentence without its full stop
      # @return [void]
      # @raise [ConfigError] when git finds no repository, or another one
      def verify!(directory, runner:, remedy:)
        return if plain?(directory)

        out, err, status = runner.capture("git", "-C", directory, "rev-parse", "--show-toplevel", "--absolute-git-dir")
        raise ConfigError, "git could not find the repository of #{directory}: #{Checkout.redact(err.strip)}. #{remedy}" unless status.success?

        root, git_directory = out.lines(chomp: true)
        root = borrowed_from(git_directory, directory, runner:) || root
        return if File.identical?(root, directory)

        raise ConfigError, "#{directory} is not a git repository of its own: git would use the one at #{root}. Nothing was changed; #{remedy}"
      rescue Errno::ENOENT
        raise ConfigError, "git is not on PATH"
      end

      # The usual case, answered without starting git: a `.git` directory, no
      # link, that is a repository whose working tree is this directory. git
      # is asked about everything else.
      #
      # @param directory [String]
      # @return [Boolean]
      def plain?(directory)
        kept = File.join(directory, ".git")
        return false if File.symlink?(kept) || !File.directory?(kept)

        tree, repository = Libgit.new(directory).place { return false }
        File.identical?(tree, directory) && File.identical?(repository, kept)
      end

      # A `.git` that is a link, or a `gitdir:` file, may name the `.git` of
      # another directory, whose repository a commit would then change. A
      # linked worktree, a submodule and a separate git directory name one
      # that is not the `.git` of any directory, and pass. So does one that
      # says, in its core.worktree, that it is this directory's.
      #
      # @param git_directory [String] where git keeps the repository
      # @param directory [String]
      # @param runner [Sources::Runner]
      # @return [String, nil] the directory whose `.git` it is; nil when it is this one's, or nobody's
      def borrowed_from(git_directory, directory, runner:)
        real = File.realpath(git_directory)
        owner = File.dirname(real)
        return if File.basename(real) != ".git" || File.identical?(owner, directory)

        owner unless claims?(real, directory, runner:)
      end

      # @param git_directory [String] an absolute path without links
      # @param directory [String]
      # @param runner [Sources::Runner]
      # @return [Boolean] whether the repository's own configuration names the directory as its working tree
      def claims?(git_directory, directory, runner:)
        out, _err, status = runner.capture("git", "-C", directory, "config", "--local", "core.worktree")
        status.success? && File.identical?(File.absolute_path(out.chomp, git_directory), directory)
      end
    end
  end
end
