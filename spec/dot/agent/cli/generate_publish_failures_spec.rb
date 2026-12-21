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
  let(:arguments) { name }
  let(:switches) { [] }
  let(:stderr) { command.stderr }
  let(:gh_calls) { FakeGh.calls(state) }
  let(:local_log) { Open3.capture2e(ProfileRepository::GIT, "-C", profile, "log", "--format=%s").first }

  before do
    world_environment.each { |key, value| set_environment_variable(key, value) }
    switches.each { |marker| FileUtils.touch(File.join(state, marker)) }
    run_command_and_stop("dota generate #{arguments}", fail_on_error: false)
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
    let(:arguments) { File.join(root, "nowhere.git") }

    it { is_expected.to have_exit_status(78) }
    it { expect(stderr).to match(/publishing failed: .*nowhere\.git/) }
    it { expect(stderr).to include("To retry: git -C #{profile} push -u origin HEAD") }
    it { expect(gh_calls).to be_empty }
    it("keeps the profile and its commit") { expect(local_log).to eq("Start my dot-agent profile\n") }
  end

  describe "when git does not know who the user is" do
    let(:identity) { false }

    it { is_expected.to have_exit_status(78) }
    it { expect(stderr).to include("no user.name and user.email configured", "git config --global user.name", "git config --global user.email") }
    it { expect(File).not_to exist(File.join(home, ".config")) }
    it { expect(gh_calls).to be_empty }
  end

  # `gh repo create` that timed out after GitHub made the repository: it
  # exists now, so the retry must not create it again.
  describe "when gh creates the repository and then fails" do
    let(:switches) { ["create-half"] }

    it { is_expected.to have_exit_status(78) }
    it { expect(stderr).to include("HTTP 504", "alan-turing/my-dot-agent-config exists, so retry by pushing to it, not by creating it") }
    it { expect(stderr).to include(%(To retry: git -C #{profile} remote add origin "$(gh repo view alan-turing/my-dot-agent-config --json url --jq .url)" && git -C #{profile} push -u origin HEAD)) }
    it { expect(stderr).not_to include("To retry: gh repo create") }
    it("keeps the profile and its commit") { expect(local_log).to eq("Start my dot-agent profile\n") }
  end

  # A commit that git refuses must not strand the generated profile: a
  # second run would be refused as "already exists".
  {
    "a pre-commit hook refuses" => ["hook says no", lambda { |hooks|
      FileUtils.mkdir_p(hooks)
      File.write(File.join(hooks, "pre-commit"), "#!/bin/sh\necho 'hook says no' >&2\nexit 1\n")
      File.chmod(0o755, File.join(hooks, "pre-commit"))
      "[core]\n\thooksPath = #{hooks}\n"
    }],
    "signing fails" => ["git commit failed", ->(_hooks) { "[commit]\n\tgpgsign = true\n[gpg]\n\tprogram = /usr/bin/false\n" }]
  }.each do |reason, (message, configure)|
    describe "when #{reason}" do
      let(:hooks) { File.join(root, "hooks") }
      let(:git_extra_config) { configure.call(hooks) }

      it { is_expected.to have_exit_status(78) }
      it { expect(stderr).to include(message) }
      it { expect(stderr).to include("nothing was published, and the generated profile was removed so the same command can be run again") }
      it("removes the profile") { expect(File).not_to exist(profile) }
      it { expect(gh_calls.grep(/repo create/)).to be_empty }

      describe "and then the same command, with git fixed" do
        before do
          File.write(git_config, "[init]\n\tdefaultBranch = main\n[user]\n\tname = Alan Turing\n\temail = alan.turing@manchester.edu\n")
          run_command_and_stop("dota generate #{arguments}", fail_on_error: false)
        end

        it { is_expected.to have_exit_status(0) }
        it { expect(local_log).to eq("Start my dot-agent profile\n") }
      end
    end
  end

  describe "into an empty directory that exists, when the commit is refused" do
    let(:git_extra_config) { "[commit]\n\tgpgsign = true\n[gpg]\n\tprogram = /usr/bin/false\n" }
    let(:arguments) { "#{name} #{expand_path("mine")}" }

    before do
      FileUtils.mkdir_p(expand_path("mine"))
      run_command_and_stop("dota generate #{arguments}", fail_on_error: false)
    end

    it { is_expected.to have_exit_status(78) }
    it("keeps the directory the owner made, and empties it") { expect(Dir.children(expand_path("mine"))).to be_empty }
  end

  describe "when the remote carries credentials" do
    let(:arguments) { "https://alan:s3cret@git.example.com/config.git" }

    it { is_expected.to have_exit_status(64) }
    it { expect(stderr).to include("put no credentials in the URL") }
    it { expect(stderr).not_to include("s3cret") }
    it { expect(File).not_to exist(File.join(home, ".config")) }
  end

  describe "without a REPO" do
    let(:arguments) { "" }

    it { is_expected.not_to have_exit_status(0) }
    it { expect(gh_calls).to be_empty }
    it { expect(File).not_to exist(File.join(home, ".config")) }
  end
end
