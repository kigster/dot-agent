# frozen_string_literal: true

module Dot
  module Agent
    module Checkout
      # Where the profile comes from, as the user typed it: whatever
      # `git clone` accepts. No shorthand is expanded, so what is cloned is
      # what was written.
      #
      # @!attribute [r] location
      #   @return [String] the URL or path, handed to git unchanged
      Repository = Data.define(:location) do
        # @param value [Object] the REPO argument
        # @return [Repository]
        # @raise [UsageError] when value is blank, starts with `-` and so would reach git
        #   as an option, or carries credentials in the URL
        def self.parse(value)
          text = value.to_s.strip
          raise UsageError, "checkout needs the repository to clone, for example git@github.com:you/my-agent-profile" if text.empty?
          raise UsageError, "#{text.inspect} starts with '-', so git would read it as an option; pass a URL or a path" if text.start_with?("-")
          raise UsageError, "put no credentials in the URL; use an ssh key, `gh auth setup-git` or a git credential helper" if Credentials.present?(text)

          new(location: text)
        end

        # @param text [String]
        # @return [String] text with the userinfo of every URL in it masked
        def self.redact(text) = Credentials.redact(text)

        # @return [String] the location, safe to print
        def display = self.class.redact(location)
      end
    end
  end
end
