# frozen_string_literal: true

require "open3"

module Dot
  module Agent
    module Checkout
      # Runs `git clone` as the user: their credentials, their SSH agent,
      # their git configuration. dota passes no protocol settings and reads
      # and stores no secret. git runs without a shell, with the repository
      # after `--` so it can never be read as an option.
      class Git
        # @param repository [Repository]
        # @param into [String] a path that does not exist yet
        # @return [void]
        # @raise [ConfigError] when git is missing or the clone fails
        def clone(repository, into:)
          _out, err, status = Open3.capture3("git", "clone", "--quiet", "--", repository.location, into)
          return if status.success?

          raise ConfigError, "git clone of #{repository.display} failed (exit #{status.exitstatus}): " \
                             "#{Repository.redact(err.strip)}"
        rescue Errno::ENOENT
          raise ConfigError, "git is not on PATH; checkout clones the profile with git"
        end
      end
    end
  end
end
