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

        # @param name [String, nil] NAME as typed
        # @param remote [String, nil] REMOTE as typed
        # @return [Plan]
        # @raise [UsageError] when REMOTE has no NAME, NAME is not a repository name, or REMOTE is refused
        def self.parse(name:, remote:)
          raise UsageError, "a remote needs a NAME: dota generate NAME REMOTE" if name.nil? && remote

          new(name: valid_name!(name), remote: (Checkout.repository(remote) if remote))
        end

        # @param text [String]
        # @return [String] text, when it is a repository name
        # @raise [UsageError] with whitespace, `..`, a leading `-`, an empty part or more than one `/`
        def self.valid_name!(text)
          parts = text.split("/", -1)
          return text if parts.length.between?(1, 2) && parts.all? { valid_segment?(it) } && !text.include?("..")

          raise UsageError, "#{text.inspect} is not a repository name: use letters, digits, `.`, `_` and `-` " \
                            "(no leading `-`, no `..`), as NAME or OWNER/NAME"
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
