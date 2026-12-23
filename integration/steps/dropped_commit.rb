# frozen_string_literal: true

require "shellwords"

# The desk takes its latest commit back the common way, a reset and a
# force-push. The laptop still has that commit, and origin is now behind it:
# a pull must not call that up to date, and a push must not publish it again.
Integration::Journey.step "local pull and push notice a commit origin dropped" do
  desk.write(desk.profile("context/taken-back.md"), "Shared by mistake.\n")
  desk.dota("local", "commit")
  desk.dota("local", "push")
  laptop.dota("local", "pull")
  dropped = laptop.git("rev-parse", "HEAD")
  desk.git("reset", "--quiet", "--hard", "HEAD~1")
  desk.git("push", "--quiet", "--force", "origin", "HEAD")

  laptop.dota("local", "push", status: 78)
  expect "origin still lacks the commit", remote_head != dropped

  said = laptop.dota("local", "pull", status: 78)
  expect "the pull names the commit origin dropped, and keeps it",
         said.include?("origin dropped a commit that your profile still has") && laptop.git("rev-parse", "HEAD") == dropped

  laptop.git(*said[/^to drop it here too: git -C \S+ (.*)$/, 1].to_s.shellsplit)
  expect "the command it gives drops it here too", laptop.git("rev-parse", "HEAD") == remote_head
end
