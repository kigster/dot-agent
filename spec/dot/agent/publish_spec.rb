# frozen_string_literal: true

require "open3"
require "stringio"
require_relative "../../support/fake_gh"
require_relative "checkout/profile_repository"

# The whole publication through its facade, with the real generator, real
# git, and a fake gh.
RSpec.describe Dot::Agent::Publish do
  subject(:publish) do
    described_class.call(repo:, paths:, reporter:, yes: true, dry_run:) { Dot::Agent::Generator.new(paths:, reporter:).call(dry_run:) }
  end

  include_context "with a fake gh"

  let(:paths) { Dot::Agent::Paths.default(env: world_environment, home:) }
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:repo) { "my-dot-agent-config" }
  let(:dry_run) { false }
  let(:gh_calls) { FakeGh.calls(state) }

  # @param directory [String]
  # @return [String] the subjects of its commits on main
  def log_of(directory) = Open3.capture2e(ProfileRepository::GIT, "-C", directory, "log", "--format=%s", "main").first

  describe ".default_repo" do
    subject(:default_repo) { described_class.default_repo(env: { "USER" => user }) }

    let(:user) { "alan" }

    it { is_expected.to eq("dot-agent-alan") }

    describe "when USER is unset" do
      let(:user) { nil }

      it { expect { default_repo }.to raise_error(Dot::Agent::UsageError, /USER is not set.*`dota local generate NAME`/) }
    end

    ["alan turing", "alan/turing", "host:alan", "..", "alan.git", "a" * 91].each do |bad|
      describe "when USER is #{bad[0, 20].inspect}" do
        let(:user) { bad }

        it { expect { default_repo }.to raise_error(Dot::Agent::UsageError, /is not a repository name; name it/) }
      end
    end
  end

  describe "to GitHub" do
    before { publish }

    it "says 'published the profile to', checks the gh calls, log", :aggregate_failures do
      expect(gh_calls).to include("repo create github.com/alan-turing/my-dot-agent-config --private")
      expect(log_of(remote_repository)).to eq("Start my dot-agent profile\n")
      expect(err.string).to include("published the profile to git@github.com:alan-turing/my-dot-agent-config.git (private)")
      expect(err.string).to include("private GitHub repository git@github.com:alan-turing/my-dot-agent-config.git, created by dota")
    end
  end

  describe "to a remote" do
    let(:repo) { File.join(root, "backup.git") }

    before do
      ProfileRepository.git(root, "init", "--quiet", "--bare", repo)
      publish
    end

    it "checks the gh calls, log", :aggregate_failures do
      expect(gh_calls).to be_empty
      expect(log_of(repo)).to eq("Start my dot-agent profile\n")
      expect(err.string).to include("push to #{repo}, which is blank")
    end
  end

  describe "as a dry run" do
    let(:dry_run) { true }

    before { publish }

    it "says 'would commit the profile as', checks the gh calls", :aggregate_failures do
      expect(gh_calls).to eq(["api user --hostname github.com --jq .login"])
      expect(File).not_to exist(profile)
      expect(err.string).to include("would commit the profile as \"Start my dot-agent profile\"")
    end
  end

  describe "with a REPO that is no repository name" do
    let(:repo) { "a/b/c" }

    it { expect { publish }.to raise_error(Dot::Agent::UsageError, /is not a repository name/) }
  end
end
