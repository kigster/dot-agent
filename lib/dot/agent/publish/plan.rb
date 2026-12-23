# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # Where the owner asked to publish, validated before anything is created:
      # REPO is a repository name (`name` or `owner/name`) to create on GitHub,
      # or the address of a repository to push to.
      #
      # REPO is an address when it holds a colon (a URL, `host:path`, a
      # transport) or starts with `/`, `./`, `../` or `~` (a path on this
      # machine); anything else is a repository name.
      #
      # @!attribute [r] name
      #   @return [String, nil] `name` or `owner/name`; nil when pushing to an address
      # @!attribute [r] remote
      #   @return [Checkout::Repository, nil] the address to push to; nil when REPO is a name
      class Plan < Data.define(:name, :remote)
        # @return [Regexp] one half of a repository name
        SEGMENT = /\A[A-Za-z0-9._-]+\z/

        # @return [Integer] the longest repository name GitHub accepts
        MAX_REPOSITORY = 100

        # @return [Integer] the longest account name GitHub accepts
        MAX_OWNER = 39

        # @return [Regexp] an scp-like address: a colon before any slash, as in `host:path`
        SCP_LIKE = %r{\A[^/]*:}

        # @return [Regexp] how a path on this machine starts
        PATH_START = %r{\A(?:/|\./|\.\./|~)}

        # Every way git writes the address of a repository on github.com: over
        # https, git or ssh, scp-like, and ssh through its https port.
        #
        # @return [Regexp]
        ON_GITHUB = %r{
          \A(?:(?:https?|git|ssh|git\+ssh|ssh\+git)://(?:[^/@]+@)?(?:www\.|ssh\.)?github\.com(?::\d+)?/+|(?:[^/@:]+@)?(?:ssh\.)?github\.com:/*)
          (?<owner>[^/]+)/+(?<repository>[^/]+?)(?:\.git)?/*\z
        }xi

        # @param location [String] an address
        # @return [String, nil] `owner/name` when it is one on github.com
        def self.slug(location)
          found = ON_GITHUB.match(location)
          return unless found && [found[:owner], found[:repository]].all? { valid_segment?(it) }

          "#{found[:owner]}/#{found[:repository]}"
        end

        # @param text [String]
        # @return [Boolean] whether text can be an account on GitHub
        def self.owner?(text) = valid_segment?(text) && !text.include?("..") && text.length <= MAX_OWNER

        # @param repo [String] REPO as typed
        # @return [Plan]
        # @raise [UsageError] when REPO is neither a repository name nor an address `clone` accepts
        def self.parse(repo:)
          text = repo.to_s
          return new(name: nil, remote: address(text)) if address?(text)

          new(name: valid_name!(text), remote: nil)
        end

        # @param text [String]
        # @return [Boolean] whether REPO names an address rather than a repository on GitHub
        def self.address?(text) = text.include?(":") || PATH_START.match?(text)

        # A local path is made absolute here, once, so the plan shows what is
        # pushed to: git would otherwise read a relative path against the
        # profile directory it runs in, not the one the user typed it in.
        #
        # @param text [String] REMOTE as typed
        # @return [Checkout::Repository]
        # @raise [UsageError] when it is refused by the rules of `clone`
        def self.address(text)
          parsed = Checkout.repository(text)
          local_path?(parsed.location) ? Checkout.repository(File.expand_path(parsed.location)) : parsed
        end

        # @param text [String]
        # @return [Boolean] whether text is a path on this machine, not a URL, an scp-like address or a transport (`ext::`)
        def self.local_path?(text) = !text.include?("://") && !text.include?("::") && !SCP_LIKE.match?(text)

        # @param text [String]
        # @return [Boolean] whether text names a repository on GitHub, with no owner
        def self.repository_name?(text)
          plan = parse(repo: text)
          plan.github? && plan.owner.nil?
        rescue UsageError
          false
        end

        # @param text [String]
        # @return [String] text, when it is a repository name
        # @raise [UsageError] with whitespace, `..`, a leading `-`, an empty part, more than one `/`,
        #   or a `.git` ending, which a path typed without `./` has
        def self.valid_name!(text)
          # No name holds an `@`, so what precedes one may be a pasted token.
          shown = text.sub(/.*@/m, "***@")
          if text.end_with?(".git")
            raise UsageError, "#{shown.inspect} reads as a path, not a GitHub repository name: " \
                              "a path starts with /, ./, ../ or ~ (./#{shown}); a name has no .git"
          end

          parts = text.split("/", -1)
          return text if parts.length.between?(1, 2) && parts.all? { valid_segment?(it) } && !text.include?("..") && short_enough?(parts)

          raise UsageError, "#{shown.inspect} is not a repository name: use letters, digits, `.`, `_` and `-` " \
                            "(no leading `-`, no `..`; at most #{MAX_REPOSITORY} characters, #{MAX_OWNER} for the owner), " \
                            "as NAME or OWNER/NAME; a path starts with /, ./, ../ or ~"
        end

        # @param parts [Array<String>] the owner, if any, then the repository
        # @return [Boolean]
        def self.short_enough?(parts)
          parts.last.length <= MAX_REPOSITORY && (parts.length == 1 || parts.first.length <= MAX_OWNER)
        end

        # @param segment [String]
        # @return [Boolean]
        def self.valid_segment?(segment) = SEGMENT.match?(segment) && !segment.start_with?("-") && segment != "."

        # @return [Boolean] whether REPO is a name, of a repository on GitHub
        def github? = remote.nil?

        # @yield [String] the name, when it has no owner
        # @yieldreturn [String] the owner
        # @return [Checkout::Repository] where to push: the address as typed, or the ssh one GitHub has for the name
        def address
          return remote unless github?

          Checkout.repository("git@github.com:#{owner ? name : "#{yield name}/#{name}"}.git")
        end

        # @return [String, nil] the owner NAME carried, if it did
        def owner = (name.split("/").first if name&.include?("/"))
      end
    end
  end
end
