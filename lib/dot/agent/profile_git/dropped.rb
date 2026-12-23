# frozen_string_literal: true

module Dot
  module Agent
    class ProfileGit
      # `origin` dropped commits that the profile still has, as when someone
      # resets the branch to an older commit and force-pushes it. A push, or
      # a merge that a push would share, would publish them again, so dota
      # refuses and names the git commands that settle it either way.
      class Dropped < ConfigError
        # @return [Integer] how many commits are named
        SHOWN = 5

        # @param commits [Array<String>] a line per dropped commit: its short name and subject, newest first
        # @param drop [String] the command that drops them here too
        # @param publish [String, nil] the command that publishes them again; nil when origin has commits of its own
        # @param lead [String, nil] what was not done because of it
        # @param dirty [Boolean] whether tracked files have changes, which git refuses to rebase over
        def initialize(commits, drop:, publish: nil, lead: nil, dirty: false)
          one = commits.size == 1
          them = one ? "it" : "them"
          listed = commits.first(SHOWN).join(", ") + (commits.size > SHOWN ? " and #{commits.size - SHOWN} more" : "")
          super("#{"#{lead}, because " if lead}origin dropped #{one ? "a commit" : "#{commits.size} commits"} that your profile still has: " \
                "#{listed}\nto drop #{them} here too#{", after `dota local commit`" if dirty}: #{drop}#{"\nto publish #{them} again: #{publish}" if publish}")
        end
      end
    end
  end
end
