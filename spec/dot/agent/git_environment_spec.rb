# frozen_string_literal: true

require "fileutils"
require "stringio"
require_relative "../../support/fake_gh"
require_relative "checkout/profile_repository"

# git sets GIT_DIR for the hooks and aliases it runs, so a dota started from
# one inherits it. The commands that create a profile must not follow it.
RSpec.describe Dot::Agent::GitEnvironment do
  include_context "with a fake gh"

  let(:unrelated) { File.join(root, "unrelated") }
  let(:paths) { Dot::Agent::Paths.default(env: world_environment, home:) }
  let(:reporter) { Dot::Agent::Reporter.new(err: StringIO.new, color: false) }
  let(:bare) { ProfileRepository.create(root) }

  # @param directory [String]
  # @return [Array<String>] the subjects of its commits
  def log_of(directory) = HermeticGit.git(directory, "log", "--format=%s", "main").lines(chomp: true)

  # Runs the block as a git hook of the unrelated repository would.
  #
  # @return [Object] what the block returns
  def in_a_hook
    ENV["GIT_DIR"] = File.join(unrelated, ".git")
    yield
  ensure
    ENV.delete("GIT_DIR")
  end

  before do
    bare
    HermeticGit.git(root, "init", "--quiet", "--initial-branch", "main", unrelated)
    HermeticGit.commit_all(unrelated, "Unrelated")
  end

  it "holds every name git lists, but for the two that carry settings" do
    listed = HermeticGit.git(root, "rev-parse", "--local-env-vars").split
    expect(listed - described_class::NAMES).to contain_exactly("GIT_CONFIG_COUNT", "GIT_CONFIG_PARAMETERS")
  end

  describe "generating and publishing a profile" do
    let(:empty) { File.join(root, "empty.git") }

    before do
      HermeticGit.git(root, "init", "--quiet", "--bare", empty)
      in_a_hook do
        Dot::Agent::Publish.call(repo: empty, paths:, reporter:, yes: true) { Dot::Agent::Generator.new(paths:, reporter:).call }
      end
    end

    it "gives the whole result", :aggregate_failures do
      expect(log_of(empty)).to eq(["Start my dot-agent profile"])
      expect(log_of(unrelated)).to eq(["Unrelated"])
      expect(HermeticGit.git(unrelated, "remote")).to eq("")
    end
  end

  describe "cloning a profile" do
    before { in_a_hook { Dot::Agent::Checkout.call(repo: bare, paths:, reporter:) } }

    it { expect(log_of(profile)).to eq(["Seed the profile"]) }
    it { expect(log_of(unrelated)).to eq(["Unrelated"]) }
  end

  describe "a source's git" do
    subject(:log) { in_a_hook { Dot::Agent::Sources::Runner.new.capture("git", "-C", bare, "log", "--format=%s", "main").first } }

    it { is_expected.to eq("Seed the profile\n") }
  end

  describe "a vendor's installer" do
    before { in_a_hook { Dot::Agent::Sources::Runner.new.shell("printf '%s' \"${GIT_DIR-unset}\" > '#{root}/seen'") } }

    it { expect(File.read(File.join(root, "seen"))).to eq("unset") }
  end
end
