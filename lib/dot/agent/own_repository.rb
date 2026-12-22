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
        out, err, status = runner.capture("git", "-C", directory, "rev-parse", "--show-toplevel")
        raise ConfigError, "git could not find the repository of #{directory}: #{Checkout.redact(err.strip)}. #{remedy}" unless status.success?

        root = out.chomp
        return if File.identical?(root, directory)

        raise ConfigError, "#{directory} is not a git repository of its own: git would use the one at #{root}. Nothing was changed; #{remedy}"
      rescue Errno::ENOENT
        raise ConfigError, "git is not on PATH"
      end
    end
  end
end
