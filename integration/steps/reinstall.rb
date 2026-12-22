# frozen_string_literal: true

Integration::Journey.step "a second install changes nothing" do
  before = desk.snapshot

  desk.dota("install")

  changes = desk.changes_since(before)
  expect "every file, mode and link is as it was#{": #{changes.join(", ")}" if changes.any?}", changes.empty?
  expect("each installer ran once", %w[fake-agent fake-tool].all? { desk.read("#{it}.runs") == "run\n" })
end
