# frozen_string_literal: true

Integration::Journey.step "a second install changes nothing" do
  before = desk.snapshot

  desk.dota("install")

  # First, since a second run of an installer also shows up as a changed file.
  expect("each installer ran once", %w[fake-agent fake-tool].all? { desk.read("#{it}.runs") == "run\n" })
  changes = desk.changes_since(before)
  expect "every file, mode and link is as it was", changes.empty?, because: changes.join(", ")
end
