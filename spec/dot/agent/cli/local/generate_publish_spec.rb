# frozen_string_literal: true

require "fileutils"
require "open3"
require_relative "../../../../support/fake_gh"
require_relative "../../checkout/profile_repository"

RSpec.describe Dot::Agent::CLI::Local::Generate, "#publish", type: :aruba do
  subject(:command) { last_command_started }

  include_context "with a fake gh"

  let(:name) { "my-dot-agent-config" }
  let(:arguments) { name }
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
    run_command_and_stop("dota local generate #{arguments}", fail_on_error: false)
  end

  describe "with a name" do
    it "exits 0, says 'published the profile to'", :aggregate_failures do # rubocop:disable RSpec/ExampleLength
      expect(command).to have_exit_status(0)
      expect(command.stdout).to eq("")
      expect(stderr).to include("published the profile to git@github.com:alan-turing/my-dot-agent-config.git (private)")
      expect(stderr).to match(/\d+ files on branch main, from /)
      expect(stderr).to include("next: `dota configure`, to choose what the profile installs")
      expect(stderr).to include("on another machine: `dota local clone git@github.com:alan-turing/my-dot-agent-config.git`")
      expect(stderr).not_to include("commit it, then")
      expect(gh_calls).to include("repo create github.com/alan-turing/my-dot-agent-config --private")
      expect(gh_calls.grep(/--public|--internal/)).to be_empty
      expect(File.stat(profile).mode & 0o777).to eq(0o700)
      expect(local_log).to eq("Start my dot-agent profile\n")
      expect(git_output(remote_repository, "log", "--format=%s", "main")).to eq("Start my dot-agent profile\n")
      expect(git_output(profile, "log", "--format=%B")).not_to match(/Co-Authored-By|Claude|Generated with/i)
      expect(git_output(profile, "log", "--format=%an <%ae>")).to eq("Alan Turing <alan.turing@manchester.edu>\n")
      expect(git_output(profile, "ls-files")).to include(".dot-agent.yml", "config/AGENTS.md")
      expect(git_output(profile, "ls-files")).not_to include("config/configuration.yml")
      expect(git_output(profile, "ls-files")).not_to include("configuration.schema.json")
      expect(git_output(profile, "status", "--porcelain")).to eq("")
      expect(HermeticGit.git(profile, "config", "remote.origin.url").strip).to eq("git@github.com:alan-turing/my-dot-agent-config.git")
    end
  end

  describe "with owner/name" do
    let(:name) { "alan-turing/my-dot-agent-config" }

    it "never asks who the user is", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(gh_calls).not_to include("api user --hostname github.com --jq .login")
      expect(gh_calls).to include("repo create github.com/alan-turing/my-dot-agent-config --private")
    end
  end

  describe "with --dry-run" do
    let(:arguments) { "#{name} --dry-run" }
    let(:git_log) { File.join(root, "git.log") }
    let(:world_environment) do
      super().merge("PATH" => "#{LoggingGit.install(File.join(root, "logging-bin"), log: git_log, hang_marker: File.join(root, "no"), pid_file: File.join(root, "no.pid"))}" \
                              "#{File::PATH_SEPARATOR}#{super().fetch("PATH")}")
    end

    it "asks gh who the user is, and nothing else, reads git's settings, and runs nothing else", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(stderr).to include("dry run: nothing committed, created or pushed, and the repository was not looked at")
      expect(stderr).to include("push it to git@github.com:alan-turing/my-dot-agent-config.git: created on GitHub, private, when it does not exist; after asking you when it is blank or not a profile; cloned instead, after asking you, when it is a profile; refused when it is public")
      expect(gh_calls).to eq(["api user --hostname github.com --jq .login"])
      expect(File.readlines(git_log, chomp: true)).to all(match(/\A(?:--version|config --get (?:github\.user|user\.username))\z/))
      expect(File).not_to exist(File.join(home, ".config"))
    end
  end

  describe "with --dry-run and an owner" do
    let(:arguments) { "alan-turing/x -n" }

    it { expect(stderr).to include("push it to git@github.com:alan-turing/x.git: created on GitHub, private, when it does not exist") }
  end

  describe "with --dry-run and a remote" do
    let(:arguments) { "git@git.example.com:alan/config.git -n" }

    it { expect(stderr).to include("push it to git@git.example.com:alan/config.git: after asking you when it is blank or not a profile; cloned instead, after asking you, when it is a profile\n") }
    it { expect(File).not_to exist(File.join(home, ".config")) }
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

    it "exits 64, says 'run gh auth login'", :aggregate_failures do
      expect(command).to have_exit_status(64)
      expect(stderr).to include("run `gh auth login`")
      expect(File).not_to exist(profile)
    end
  end

  describe "when gh cannot tell whether the repository exists" do
    let(:switches) { ["view-broken"] }

    it "exits 78, says 'cannot check whether alan-turing/my-dot-agent-config'", :aggregate_failures do
      expect(command).to have_exit_status(78)
      expect(stderr).to include("cannot check whether alan-turing/my-dot-agent-config exists: error connecting")
      expect(File).not_to exist(profile)
    end
  end

  ["a..b", "a/b/c", "a/-b", "name;touch x"].each do |bad|
    describe "with the name #{bad.inspect}" do
      let(:arguments) { "'#{bad}'" }

      it { is_expected.to have_exit_status(64) }
      it { expect(stderr).to include("is not a repository name") }
      it { expect(gh_calls).to be_empty }
      it { expect(File).not_to exist(File.join(home, ".config")) }
    end
  end

  describe "with a remote" do
    let(:remote) { File.join(root, "elsewhere.git") }
    let(:arguments) { "#{remote} -y" }

    around do |example|
      FileUtils.mkdir_p(root)
      system(ProfileRepository::GIT, "init", "--quiet", "--bare", remote, exception: true)
      example.run
    end

    it "exits 0, checks the gh calls, git output", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(gh_calls).to be_empty
      expect(stderr).to include("published the profile to #{remote}")
      expect(stderr).to include("on another machine: `dota local clone #{remote}`")
      expect(git_output(remote, "log", "--format=%s", "main")).to eq("Start my dot-agent profile\n")
      expect(git_output(profile, "remote", "get-url", "origin").strip).to eq(remote)
    end
  end

  # git runs in the profile directory: a path typed relative to where the
  # user is must be made absolute first, or it points somewhere else there.
  describe "with a remote given as a relative path" do
    let(:arguments) { "./elsewhere/backup.git -y" }
    let(:backup) { expand_path("elsewhere/backup.git") }

    around do |example|
      FileUtils.mkdir_p(expand_path("elsewhere"))
      system(ProfileRepository::GIT, "init", "--quiet", "--bare", backup, exception: true)
      example.run
    end

    it "exits 0, checks the origin", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(stderr).to include("published the profile to #{backup}")
      expect(git_output(profile, "remote", "get-url", "origin").strip).to eq(backup)
      expect(git_output(backup, "log", "--format=%s", "main")).to eq("Start my dot-agent profile\n")
    end
  end
end
