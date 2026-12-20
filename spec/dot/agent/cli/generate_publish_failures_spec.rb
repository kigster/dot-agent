# frozen_string_literal: true

require "fileutils"
require "open3"
require_relative "../../../support/fake_gh"
require_relative "../checkout/profile_repository"

# What is left, and what is said, when publishing goes wrong.
RSpec.describe Dot::Agent::CLI::Generate, "#publish_failures", type: :aruba do
  subject(:command) { last_command_started }

  include_context "with a fake gh"

  let(:name) { "my-dot-agent-config" }
  let(:arguments) { "#{name} -y" }
  let(:switches) { [] }
  let(:asked) { nil }
  let(:stderr) { command.stderr }
  let(:gh_calls) { FakeGh.calls(state) }
  let(:local_log) { Open3.capture2e(ProfileRepository::GIT, "-C", profile, "log", "--format=%s").first }

  before do
    world_environment.each { |key, value| set_environment_variable(key, value) }
    switches.each { |marker| FileUtils.touch(File.join(state, marker)) }
    allow_any_instance_of(described_class).to receive(:prompt).and_return(asked) if asked # rubocop:disable RSpec/AnyInstance
    run_command_and_stop("dota generate --flow minimal #{arguments}", fail_on_error: false)
  end

  describe "when gh cannot create the repository" do
    let(:switches) { ["create-fails"] }

    it { is_expected.to have_exit_status(78) }
    it { expect(stderr).to include("publishing failed: HTTP 502: Bad Gateway") }
    it { expect(stderr).to include("the profile is committed in ~/.config/dot-agent/profile and nothing else changed here") }
    it { expect(stderr).to include("To retry: gh repo create alan-turing/my-dot-agent-config --private --source #{profile} --remote origin --push") }
    it("keeps the profile and its commit") { expect(local_log).to eq("Start my dot-agent profile\n") }
    its(:stdout) { is_expected.to eq("") }
  end

  describe "when the push to a remote fails" do
    let(:arguments) { "#{name} #{File.join(root, "nowhere.git")} -y" }

    it { is_expected.to have_exit_status(78) }
    it { expect(stderr).to match(/publishing failed: .*nowhere\.git/) }
    it { expect(stderr).to include("To retry: git -C #{profile} push -u origin HEAD") }
    it { expect(gh_calls).to be_empty }
    it("keeps the profile and its commit") { expect(local_log).to eq("Start my dot-agent profile\n") }
  end

  describe "when git does not know who the user is" do
    let(:identity) { false }

    it { is_expected.to have_exit_status(78) }
    it { expect(stderr).to include("git does not know who you are", "git config --global user.name", "git config --global user.email") }
    it { expect(File).not_to exist(File.join(home, ".config")) }
    it { expect(gh_calls).to be_empty }
  end

  describe "when the remote carries credentials" do
    let(:arguments) { "#{name} https://alan:s3cret@git.example.com/config.git -y" }

    it { is_expected.to have_exit_status(64) }
    it { expect(stderr).to include("put no credentials in the URL") }
    it { expect(stderr).not_to include("s3cret") }
    it { expect(File).not_to exist(File.join(home, ".config")) }
  end

  describe "when the owner is interrupted at the question" do
    let(:arguments) { name }
    let(:asked) { instance_double(TTY::Prompt).tap { |prompt| allow(prompt).to receive(:yes?).and_raise(Interrupt) } }

    it { is_expected.to have_exit_status(130) }
    it { expect(stderr).to include("interrupted; the profile is committed in", "To publish it: gh repo create alan-turing/my-dot-agent-config") }
    it("keeps the profile and its commit") { expect(local_log).to eq("Start my dot-agent profile\n") }
  end

  describe "without a name" do
    let(:arguments) { "" }

    it { is_expected.to have_exit_status(0) }
    it { expect(gh_calls).to be_empty }
    it { expect(stderr).to include("next: commit it, then edit and install from it") }
    it { expect(Open3.capture2e(ProfileRepository::GIT, "-C", profile, "rev-parse", "--verify", "HEAD").last).not_to be_success }
  end

  describe "when a remote reaches the command without a name" do
    let(:bare_command) { described_class.new }

    before { allow(bare_command).to receive(:err).and_return(StringIO.new) }

    it { expect { bare_command.call(remote: "git@git.example.com:alan/config.git") }.to raise_error(Dot::Agent::UsageError, /a remote needs a NAME/) }
  end
end
