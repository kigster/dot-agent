# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # What the owner asked to publish, validated before anything is created:
      # a repository name (`name` or `owner/name`) and, optionally, an address
      # to push to instead of creating the repository on GitHub.
      #
      # @!attribute [r] name
      #   @return [String] `name` or `owner/name`
      # @!attribute [r] remote
      #   @return [Checkout::Repository, nil] the address to push to; nil for GitHub through `gh`
      class Plan < Data.define(:name, :remote)
        # @return [Regexp] one half of a repository name
        SEGMENT = /\A[A-Za-z0-9._-]+\z/

        # @return [Integer] the longest repository name GitHub accepts
        MAX_REPOSITORY = 100

        # @return [Integer] the longest account name GitHub accepts
        MAX_OWNER = 39

        # @return [Regexp] an scp-like address: a colon before any slash, as in `host:path`
        SCP_LIKE = %r{\A[^/]*:}

        # @param name [String, nil] NAME as typed
        # @param remote [String, nil] REMOTE as typed
        # @return [Plan]
        # @raise [UsageError] when REMOTE has no NAME, NAME is not a repository name, or REMOTE is refused
        def self.parse(name:, remote:)
          raise UsageError, "a remote needs a NAME: dota generate NAME REMOTE" if name.nil? && remote

          new(name: valid_name!(name), remote: (address(remote) if remote))
        end

        # A local path is made absolute here, once, so the plan shows what is
        # pushed to: git would otherwise read a relative path against the
        # profile directory it runs in, not the one the user typed it in.
        #
        # @param text [String] REMOTE as typed
        # @return [Checkout::Repository]
        # @raise [UsageError] when it is refused by the rules of `checkout`
        def self.address(text)
          parsed = Checkout.repository(text)
          local_path?(parsed.location) ? Checkout.repository(File.expand_path(parsed.location)) : parsed
        end

        # @param text [String]
        # @return [Boolean] whether text is a path on this machine, not a URL, an scp-like address or a transport (`ext::`)
        def self.local_path?(text) = !text.include?("://") && !text.include?("::") && !SCP_LIKE.match?(text)

        # @param text [String]
        # @return [String] text, when it is a repository name
        # @raise [UsageError] with whitespace, `..`, a leading `-`, an empty part or more than one `/`
        def self.valid_name!(text)
          parts = text.split("/", -1)
          return text if parts.length.between?(1, 2) && parts.all? { valid_segment?(it) } && !text.include?("..") && short_enough?(parts)

          raise UsageError, "#{text.inspect} is not a repository name: use letters, digits, `.`, `_` and `-` " \
                            "(no leading `-`, no `..`; at most #{MAX_REPOSITORY} characters, #{MAX_OWNER} for the owner), " \
                            "as NAME or OWNER/NAME"
        end

        # @param parts [Array<String>] the owner, if any, then the repository
        # @return [Boolean]
        def self.short_enough?(parts)
          parts.last.length <= MAX_REPOSITORY && (parts.length == 1 || parts.first.length <= MAX_OWNER)
        end

        # @param segment [String]
        # @return [Boolean]
        def self.valid_segment?(segment) = SEGMENT.match?(segment) && !segment.start_with?("-") && segment != "."

        # @return [Boolean] whether the repository is created on GitHub through `gh`
        def github? = remote.nil?

        # @return [String, nil] the owner NAME carried, if it did
        def owner = (name.split("/").first if name.include?("/"))

        # @return [String] the repository name without an owner
        def short_name = name.split("/").last
      end
    end
  end
end
