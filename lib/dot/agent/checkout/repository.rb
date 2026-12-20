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
      class Repository < Data.define(:location)
        # @return [Regexp] the password in a URL such as https://alan:secret@host/repo
        SECRET = %r{(?<=://)([^/@:\s]+):[^/@\s]*@}

        # @param value [Object] the REPO argument
        # @return [Repository]
        # @raise [UsageError] when value is blank, or starts with `-` and so would
        #   reach git as an option instead of a repository
        def self.parse(value)
          text = value.to_s.strip
          raise UsageError, "checkout needs the repository to clone, for example git@github.com:you/my-agent-profile" if text.empty?
          raise UsageError, "#{text.inspect} starts with '-', so git would read it as an option; pass a URL or a path" if text.start_with?("-")

          new(location: text)
        end

        # @param text [String]
        # @return [String] text with any password inside a URL replaced by `***`
        def self.redact(text) = text.gsub(SECRET, '\1:***@')

        # @return [String] the location, safe to print: a URL's password is hidden
        def display = self.class.redact(location)
      end
    end
  end
end
