# frozen_string_literal: true

Integration::Journey.step "concept explains dota and draws how it works" do
  before = desk.snapshot

  expect "explain prints the document", desk.dota("concept", "explain", show: 3).include?("dota install")
  expect "show draws the flowcharts", desk.dota("concept", "show", show: 8).match?(/│ +dota install +│/)
  expect "neither writes anything", desk.changes_since(before).empty?

  desk.dota("concept", "explain", "--markdown", "-o", desk.path("dota.md"))
  expect "explain -o saves the document as Markdown", desk.read("dota.md").to_s.match?(/\A# .*dota install/m)
end
