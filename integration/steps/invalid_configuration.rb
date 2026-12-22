# frozen_string_literal: true

Integration::Journey.step "local commit refuses an invalid configuration" do
  file = desk.profile("config/configuration.yml")
  valid = desk.read(file)
  invalid = valid.sub("sources:", "surces:")
  head = desk.git("rev-parse", "HEAD")
  desk.write(file, invalid)

  output = desk.dota("local", "commit", status: 78)

  expect "it names the bad key", output.include?("surces")
  expect "nothing is committed or staged", desk.git("rev-parse", "HEAD") == head && desk.git("diff", "--cached", "--name-only").empty?
  expect "the file stays as it was left", desk.read(file) == invalid
  desk.write(file, valid)
end
