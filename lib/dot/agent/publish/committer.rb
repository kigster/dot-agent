# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # Commits the generated profile. It sets no identity: the commit is made
      # as whoever git says the user is, or it is not made.
      class Committer
        # @return [String] the commit message generate suggests and publish uses
        MESSAGE = "Start my dot-agent profile"

        # @param git [Git] runs `git`
        def initialize(git: Git.new)
          @git = git
        end

        # Asks git the question `git commit` asks, before anything is written.
        #
        # @return [void]
        # @raise [ConfigError] when git has no name and email to commit as
        def identity!
          result = git.call("var", "GIT_AUTHOR_IDENT")
          return if result.success?

          raise ConfigError, "git does not know who you are, so it cannot commit: #{result.detail}\n" \
                             "set it with `git config --global user.name \"Your Name\"` and " \
                             "`git config --global user.email you@example.com`, then try again"
        end

        # @param directory [String] the profile
        # @return [void]
        # @raise [ConfigError] when git cannot stage or commit
        def commit(directory)
          check(git.call("-C", directory, "add", "--all"), "git add")
          check(git.call("-C", directory, "commit", "--quiet", "-m", MESSAGE), "git commit")
        end

        # @param directory [String]
        # @return [Integer] how many files the repository tracks
        def file_count(directory) = git.call("-C", directory, "ls-files").out.lines.count

        # @param directory [String]
        # @return [String] the checked-out branch
        def branch(directory) = git.call("-C", directory, "symbolic-ref", "--short", "HEAD").out.strip

        private

        # @return [Git]
        attr_reader :git

        # @param result [Result]
        # @param what [String]
        # @return [void]
        # @raise [ConfigError]
        def check(result, what)
          raise ConfigError, "#{what} failed: #{result.detail}" unless result.success?
        end
      end
    end
  end
end
