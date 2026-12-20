# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # Commits the generated profile. It sets no identity: the commit is made
      # as whoever git says the user is, or it is not made.
      class Committer
        # @return [String] the commit message generate suggests and publish uses
        MESSAGE = "Start my dot-agent profile"

        # @return [String] the setting that makes git refuse an identity it would have to guess
        CONFIG_ONLY = "user.useConfigOnly=true"

        # @param git [Git] runs `git`
        def initialize(git: Git.new)
          @git = git
        end

        # Asks git who it would commit as, in the configuration only: git's
        # own guess (`login@hostname`, from the account and the machine) is
        # not an identity, so it is refused instead of published.
        #
        # @param directory [String, nil] the repository whose local configuration counts too; nil before it exists
        # @return [void]
        # @raise [ConfigError] when git has no configured name and email to commit as
        def identity!(directory = nil)
          %w[GIT_AUTHOR_IDENT GIT_COMMITTER_IDENT].each do |ident|
            result = git.call(*in_directory(directory), "-c", CONFIG_ONLY, "var", ident)
            next if result.success?

            raise ConfigError, "git has no user.name and user.email configured, so it cannot commit as you: #{result.detail}\n" \
                               "set them with `git config --global user.name \"Your Name\"` and " \
                               "`git config --global user.email you@example.com`, then try again"
          end
        end

        # @param directory [String] the profile
        # @return [void]
        # @raise [ConfigError] when git has no identity, or cannot stage or commit
        def commit(directory)
          identity!(directory)
          check(git.call("-C", directory, "add", "--all"), "git add")
          check(git.call("-C", directory, "-c", CONFIG_ONLY, "commit", "--quiet", "-m", MESSAGE), "git commit")
        end

        # @param directory [String]
        # @return [Integer] how many files the repository tracks
        # @raise [ConfigError] when git cannot list them
        def file_count(directory) = output(git.call("-C", directory, "ls-files"), "git ls-files").lines.count

        # @param directory [String]
        # @return [String] the checked-out branch
        # @raise [ConfigError] when git cannot name it
        def branch(directory) = output(git.call("-C", directory, "symbolic-ref", "--short", "HEAD"), "git symbolic-ref").strip

        private

        # @return [Git]
        attr_reader :git

        # @param directory [String, nil]
        # @return [Array<String>] the arguments that point git at the directory, or none
        def in_directory(directory) = directory ? ["-C", directory] : []

        # @param result [Result]
        # @param what [String]
        # @return [void]
        # @raise [ConfigError]
        def check(result, what)
          raise ConfigError, "#{what} failed: #{result.detail}" unless result.success?
        end

        # @param result [Result]
        # @param what [String]
        # @return [String] what git printed
        # @raise [ConfigError] when git failed
        def output(result, what)
          check(result, what)
          result.out
        end
      end
    end
  end
end
