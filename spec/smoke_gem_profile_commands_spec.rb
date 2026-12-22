# frozen_string_literal: true

require_relative "support/fake_gh"
require_relative "support/hermetic_git"

load File.expand_path("../bin/smoke-gem", __dir__) unless defined?(SmokeGem)

# `bin/smoke-gem` runs its profile commands against the built gem, which only
# CI and `just release-check` do. These examples run the same commands, with
# the same git identity, through the CLI of this checkout, so a command the
# CLI no longer accepts fails here first.
RSpec.describe SmokeGem, ".profile_commands", type: :aruba do
  subject(:commands) { described_class.profile_commands(remote: bare, profile: target) }

  include_context "with a fake gh"

  let(:bare) { File.join(root, "profile.git") }
  let(:target) { File.join(root, "profile") }
  let(:identity) { false }
  let(:statuses) do
    commands.map do |words|
      run_command_and_stop(words.join(" "), fail_on_error: false)
      [words.first(3).join(" "), last_command_started.exit_status]
    end
  end

  before do
    world_environment.merge(Integration::CleanRoom::IDENTITY).each { |key, value| set_environment_variable(key, value) }
    HermeticGit.git(root, "init", "--quiet", "--bare", bare)
  end

  it { expect(statuses).to all(satisfy { |(_, status)| status.zero? }) }

  it "writes a configuration that names no source" do
    statuses
    expect(File.read(File.join(target, "config", "configuration.yml"))).to include("sources: []")
  end

  it "publishes the profile to the bare repository" do
    statuses
    expect(HermeticGit.git(bare, "log", "--all", "--format=%s")).to eq("Start my dot-agent profile\n")
  end
end
