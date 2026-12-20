# frozen_string_literal: true

require "fileutils"
require "open3"
require_relative "../../../support/fake_gh"
require_relative "../checkout/profile_repository"

RSpec.describe Dot::Agent::CLI::Generate, "#publish", type: :aruba do
  subject(:command) { last_command_started }

  include_context "with a fake gh"

  let(:name) { "my-dot-agent-config" }
  let(:arguments) { "#{name} -y" }
  let(:switches) { [] }
  let(:stderr) { command.stderr }
  let(:gh_calls) { FakeGh.calls(state) }
  # The one commit message of the local profile, or nil when it has none.
  let(:local_log) { git_output(profile, "log", "--format=%s") }

  # @param directory [String]
  # @param arguments [Array<String>]
  # @return [String] what real git prints, STDERR included
  def git_output(directory, *)
    Open3.capture2e(ProfileRepository::GIT, "-C", directory, *).first
  end

  before do
    world_environment.each { |key, value| set_environment_variable(key, value) }
    switches.each { |marker| FileUtils.touch(File.join(state, marker)) }
    run_command_and_stop("dota generate --flow minimal #{arguments}", fail_on_error: false)
  end

  describe "with a name and -y" do
    it { is_expected.to have_exit_status(0) }
    its(:stdout) { is_expected.to eq("") }
    it { expect(stderr).to include("published the profile to alan-turing/my-dot-agent-config (private)") }
    it { expect(stderr).to match(/\d+ files on branch main, from /) }
    it { expect(stderr).to include("next: `dota configure`, then `dota install --dry-run`, then `dota install`") }
    it { expect(stderr).to include("on another machine: `dota checkout https://github.com/alan-turing/my-dot-agent-config`") }
    it { expect(stderr).not_to include("commit it, then") }
    it { expect(gh_calls).to include("repo create alan-turing/my-dot-agent-config --private --source #{profile} --remote origin --push") }
    it { expect(gh_calls.grep(/--public|--internal/)).to be_empty }
    it { expect(File.stat(profile).mode & 0o777).to eq(0o700) }
    it { expect(local_log).to eq("Start my dot-agent profile\n") }
    it { expect(git_output(remote_repository, "log", "--format=%s", "main")).to eq("Start my dot-agent profile\n") }
    it { expect(git_output(profile, "log", "--format=%B")).not_to match(/Co-Authored-By|Claude|Generated with/i) }
    it { expect(git_output(profile, "log", "--format=%an <%ae>")).to eq("Alan Turing <alan.turing@manchester.edu>\n") }
    it { expect(git_output(profile, "ls-files")).to include(".dot-agent.yml", "config/configuration.yml") }
    it { expect(git_output(profile, "ls-files")).not_to include("configuration.schema.json") }
    it { expect(git_output(profile, "status", "--porcelain")).to eq("") }
    it { expect(git_output(profile, "remote", "get-url", "origin").strip).to eq(remote_repository) }
  end

  describe "with owner/name" do
    let(:name) { "alan-turing/my-dot-agent-config" }

    it { is_expected.to have_exit_status(0) }
    it("never asks gh who is signed in") { expect(gh_calls).not_to include("api user --jq .login") }
    it { expect(gh_calls).to include(%r{\Arepo create alan-turing/my-dot-agent-config --private }) }
  end

  describe "with --dry-run" do
    let(:arguments) { "#{name} --dry-run" }
    let(:git_log) { File.join(root, "git.log") }
    let(:world_environment) do
      super().merge("PATH" => "#{LoggingGit.install(File.join(root, "logging-bin"), log: git_log, hang_marker: File.join(root, "no"), pid_file: File.join(root, "no.pid"))}" \
                              "#{File::PATH_SEPARATOR}#{super().fetch("PATH")}")
    end

    it { is_expected.to have_exit_status(0) }
    it { expect(stderr).to include("dry run: no commit, no network, no `gh` call") }
    it { expect(stderr).to include("create the private GitHub repository my-dot-agent-config under your signed-in account and push") }
    it { expect(gh_calls).to be_empty }
    it("runs no git beyond the generator's own version check") { expect(File.readlines(git_log, chomp: true)).to eq(["--version"]) }
    it { expect(File).not_to exist(File.join(home, ".config")) }
  end

  describe "with --dry-run and an owner" do
    let(:arguments) { "alan-turing/x -n" }

    it { expect(stderr).to include("create the private GitHub repository alan-turing/x and push") }
  end

  describe "with --dry-run and a remote" do
    let(:arguments) { "#{name} git@git.example.com:alan/config.git -n" }

    it { expect(stderr).to include("push it to git@git.example.com:alan/config.git") }
    it { expect(File).not_to exist(File.join(home, ".config")) }
  end

  describe "without -y and with nobody at a terminal" do
    let(:arguments) { name }

    it { is_expected.to have_exit_status(64) }
    it { expect(stderr).to include("pass -y") }
    it { expect(gh_calls).to be_empty }
    it { expect(File).not_to exist(profile) }
  end

  describe "when gh is not installed" do
    let(:world_environment) { super().merge("PATH" => git_only_bin) }
    # A PATH holding git and nothing else, so `gh` is not found.
    let(:git_only_bin) do
      File.join(root, "only-git").tap do |bin|
        FileUtils.mkdir_p(bin)
        File.symlink(ProfileRepository::GIT, File.join(bin, "git"))
      end
    end

    it { is_expected.to have_exit_status(64) }
    it { expect(stderr).to include("needs the GitHub CLI (gh), which is not installed", "gh auth login") }
    it { expect(File).not_to exist(profile) }
  end

  describe "when gh is not signed in" do
    let(:switches) { ["signed-out"] }

    it { is_expected.to have_exit_status(64) }
    it { expect(stderr).to include("run `gh auth login`") }
    it { expect(File).not_to exist(profile) }
  end

  describe "when the repository exists" do
    let(:switches) { ["exists"] }

    it { is_expected.to have_exit_status(78) }
    it { expect(stderr).to include("alan-turing/my-dot-agent-config already exists on GitHub; use `dota checkout <url>` to fetch it") }
    it { expect(File).not_to exist(profile) }
    it { expect(gh_calls.grep(/repo create/)).to be_empty }
  end

  describe "when gh cannot tell whether the repository exists" do
    let(:switches) { ["view-broken"] }

    it { is_expected.to have_exit_status(78) }
    it { expect(stderr).to include("cannot check whether alan-turing/my-dot-agent-config exists: error connecting") }
    it { expect(File).not_to exist(profile) }
  end

  ["a..b", "a/b/c", "a/-b", "name;touch x"].each do |bad|
    describe "with the name #{bad.inspect}" do
      let(:arguments) { "'#{bad}' -y" }

      it { is_expected.to have_exit_status(64) }
      it { expect(stderr).to include("is not a repository name") }
      it { expect(gh_calls).to be_empty }
      it { expect(File).not_to exist(File.join(home, ".config")) }
    end
  end

  describe "with a remote" do
    let(:remote) { File.join(root, "elsewhere.git") }
    let(:arguments) { "#{name} #{remote} -y" }

    around do |example|
      FileUtils.mkdir_p(root)
      system(ProfileRepository::GIT, "init", "--quiet", "--bare", remote, exception: true)
      example.run
    end

    it { is_expected.to have_exit_status(0) }
    it { expect(gh_calls).to be_empty }
    it { expect(stderr).to include("published the profile to #{remote}") }
    it { expect(stderr).to include("on another machine: `dota checkout #{remote}`") }
    it { expect(git_output(remote, "log", "--format=%s", "main")).to eq("Start my dot-agent profile\n") }
    it { expect(git_output(profile, "remote", "get-url", "origin").strip).to eq(remote) }
  end

  # git runs in the profile directory: a path typed relative to where the
  # user is must be made absolute first, or it points somewhere else there.
  describe "with a remote given as a relative path" do
    let(:arguments) { "#{name} ./elsewhere/backup.git -y" }
    let(:backup) { expand_path("elsewhere/backup.git") }

    around do |example|
      FileUtils.mkdir_p(expand_path("elsewhere"))
      system(ProfileRepository::GIT, "init", "--quiet", "--bare", backup, exception: true)
      example.run
    end

    it { is_expected.to have_exit_status(0) }
    it { expect(stderr).to include("published the profile to #{backup}") }
    it { expect(git_output(profile, "remote", "get-url", "origin").strip).to eq(backup) }
    it { expect(git_output(backup, "log", "--format=%s", "main")).to eq("Start my dot-agent profile\n") }
  end
end
