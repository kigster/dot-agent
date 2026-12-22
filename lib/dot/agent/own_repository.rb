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
        out, err, status = runner.capture("git", "-C", directory, "rev-parse", "--show-toplevel", "--absolute-git-dir")
        raise ConfigError, "git could not find the repository of #{directory}: #{Checkout.redact(err.strip)}. #{remedy}" unless status.success?

        root, git_directory = out.lines(chomp: true)
        root = borrowed_from(git_directory, directory) || root
        return if File.identical?(root, directory)

        raise ConfigError, "#{directory} is not a git repository of its own: git would use the one at #{root}. Nothing was changed; #{remedy}"
      rescue Errno::ENOENT
        raise ConfigError, "git is not on PATH"
      end

      # A `.git` that is a link, or a `gitdir:` file, may name the `.git` of
      # another directory, whose repository a commit would then change. A
      # linked worktree, a submodule and a separate git directory name one
      # that is not the `.git` of any directory, and pass.
      #
      # @param git_directory [String] where git keeps the repository
      # @param directory [String]
      # @return [String, nil] the directory whose `.git` it is; nil when it is this one's, or nobody's
      def borrowed_from(git_directory, directory)
        real = File.realpath(git_directory)
        owner = File.dirname(real)
        owner if File.basename(real) == ".git" && !File.identical?(owner, directory)
      end
    end
  end
end
