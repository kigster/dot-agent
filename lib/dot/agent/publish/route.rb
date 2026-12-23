# frozen_string_literal: true

require "tmpdir"

module Dot
  module Agent
    module Publish
      # Where git really goes for an address. `insteadOf` rewrites one, and
      # `pushInsteadOf` or a `pushurl` sends a push somewhere else than a
      # fetch. What was found out about a repository says nothing about another,
      # so a push that would end in one is refused.
      class Route
        # The host of an ssh address, and the path on it.
        #
        # @return [Regexp]
        SSH = %r{\A(?:(?:ssh|git\+ssh|ssh\+git)://(?:[^/@]+@)?(?<host>[^/:@]+)(?::\d+)?/+|(?:[^/@:]+@)?(?<host>[^/:@]+):(?!:|//))(?<path>.+)\z}i

        # @param git [Git]
        # @param command [Command] runs `ssh`
        def initialize(git: Git.new, command: Command.new)
          @git = git
          @command = command
        end

        # @param remote [Checkout::Repository]
        # @return [String] the address git reads
        # @raise [ConfigError] when git cannot tell
        def read_address(remote) = ask("ls-remote", "--get-url", remote.location).strip

        # @param remote [Checkout::Repository]
        # @return [String, nil] `owner/name` when it is a repository on github.com, by whatever name, or
        #   a copy on this machine that git reads instead; nil when git goes to another host
        def slug(remote) = slug_of(read_address(remote)) || (Plan.slug(remote.location) if local?(remote))

        # @param remote [Checkout::Repository]
        # @return [Boolean] whether it is on this machine, where nobody else is let in by an address
        def local?(remote)
          address = read_address(remote)
          address.start_with?("file://") || Plan.local_path?(address)
        end

        # @param remote [Checkout::Repository] the repository that was looked at
        # @param directory [String, nil] the profile, when it has an `origin`; nil for one that is not there yet
        # @return [void]
        # @raise [ConfigError] when a push to `origin` would reach any other repository
        def verify!(remote, directory: nil)
          looked_at = read_address(remote)
          others = push_addresses(remote, directory).reject { same?(it, looked_at) }
          return if others.empty?

          raise ConfigError, "git reads #{remote.display}, and would push to #{others.map { Checkout.mask(it) }.join(" and ")}, " \
                             "which dota did not look at. Nothing was pushed. Look for pushurl and pushInsteadOf in " \
                             "`git config --show-origin --get-regexp '^(remote|url)\\.'`#{", run in #{directory}" if directory}"
        end

        private

        # @return [Git]
        attr_reader :git

        # @return [Command]
        attr_reader :command

        # @param remote [Checkout::Repository]
        # @param directory [String, nil]
        # @return [Array<String>] every address a push to `origin` goes to
        # @raise [ConfigError]
        def push_addresses(remote, directory)
          return ask("-C", directory, "remote", "get-url", "--push", "--all", "origin").lines(chomp: true) if directory

          Dir.mktmpdir("dot-agent-route") do |scratch|
            ask("init", "--quiet", scratch)
            ask("-C", scratch, "remote", "add", "origin", remote.location)
            push_addresses(remote, scratch)
          end
        end

        # @param one [String]
        # @param other [String]
        # @return [Boolean] whether both addresses name one repository, such as over https and over ssh
        def same?(one, other)
          return true if one == other

          slug = slug_of(one)
          !slug.nil? && slug.casecmp?(slug_of(other).to_s)
        end

        # An ssh configuration gives github.com other names, one for each of
        # somebody's accounts: `git@github-work:owner/name`.
        #
        # @param address [String]
        # @return [String, nil]
        def slug_of(address)
          Plan.slug(address) || SSH.match(address)&.then { |ssh| Plan.slug("git@#{real_host(ssh[:host])}:#{ssh[:path]}") }
        end

        # Asks ssh, which connects to nothing for this.
        #
        # @param host [String]
        # @return [String, nil] the host its configuration has for that name; nil when it does not say
        def real_host(host)
          return if host.start_with?("-")

          command.call("ssh", "-G", host).out[/^hostname (\S+)$/i, 1]
        rescue Missing
          nil
        end

        # @param arguments [Array<String>]
        # @return [String] what git printed
        # @raise [ConfigError]
        def ask(*)
          result = git.call(*)
          return result.out if result.success?

          raise ConfigError, "cannot tell where git would push: #{Checkout.redact(result.detail)}"
        end
      end
    end
  end
end
