# frozen_string_literal: true

Integration::Journey.step "local push sends it to the remote" do
  desk.dota("local", "push")

  expect "the remote holds the commit", remote_head == desk.git("rev-parse", "HEAD")
end
