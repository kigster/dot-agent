# frozen_string_literal: true

require "tmpdir"

module Dot
  module Agent
    module Publish
      # What a repository holds, read with git as the user, so every address
      # git accepts can be asked.
      class Contents
        # @param paths [Paths] knows which files make a profile
        # @param git [Git]
        def initialize(paths:, git: Git.new)
          @paths = paths
          @git = git
        end

        # @param remote [Checkout::Repository]
        # @return [Occupant, nil] nil when the repository is blank
        # @raise [Unreachable] when git cannot read it
        # @raise [ConfigError] when it cannot be cloned
        def read(remote)
          listing = git.call("ls-remote", "--symref", "--", remote.location)
          raise Unreachable, "cannot read #{remote.display}: #{Checkout.redact(listing.detail)}" unless listing.success?

          refs = listing.out.scan(/^(\h+)\t(\S+)$/).to_h(&:reverse)
          return if refs.empty?

          branch = listing.out[%r{^ref: refs/heads/(\S+)\tHEAD$}, 1] || another_branch(refs)
          Occupant.new(branch: branch || "main", commit: refs["refs/heads/#{branch}"].to_s, problems: problems(remote, branch))
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Git]
        attr_reader :git

        # HEAD may name a branch nobody pushed, and what matters is on another.
        #
        # @param refs [Hash{String => String}] the names in the repository, and the commit of each
        # @return [String, nil] `main`, or else the first branch there is; nil when it holds tags only
        def another_branch(refs)
          branches = refs.keys.filter_map { it.delete_prefix("refs/heads/") if it.start_with?("refs/heads/") }
          branches.include?("main") ? "main" : branches.first
        end

        # @param remote [Checkout::Repository]
        # @param branch [String, nil]
        # @return [Array<String>] why it is not a profile, configured or not
        # @raise [ConfigError]
        def problems(remote, branch)
          Dir.mktmpdir("dot-agent-look") do |scratch|
            clone = git.call("clone", "--quiet", "--depth", "1", *(["--branch", branch] if branch), "--", remote.location, scratch)
            raise ConfigError, "cannot look into #{remote.display}: #{Checkout.redact(clone.detail)}. Nothing was changed" unless clone.success?

            Checkout.problems(paths.with(profile: scratch), configured: false)
          end
        end
      end
    end
  end
end
