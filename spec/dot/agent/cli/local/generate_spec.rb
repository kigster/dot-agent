# frozen_string_literal: true

require "fileutils"
require "open3"
require_relative "../../../../support/fake_gh"
require_relative "../../checkout/profile_repository"

# What `generate` puts in the profile, and what it refuses. The repository
# it publishes to here is a bare one on disk, so only real git runs.
RSpec.describe Dot::Agent::CLI::Local::Generate, type: :aruba do
  subject(:command) { last_command_started }

  include_context "with a fake gh"

  let(:bare) { File.join(root, "profile.git") }
  let(:arguments) { bare }
  let(:stderr) { command.stderr }
  let(:config_home) { File.join(home, ".config") }

  # @return [Array<String>] every file in the profile, outside its .git
  def profile_files
    Dir.glob("**/*", File::FNM_DOTMATCH, base: profile).reject { it.start_with?(".git/") || it == ".git" }
       .select { File.file?(File.join(profile, it)) }.sort
  end

  # @param directory [String]
  # @return [String] what real git prints, STDERR included
  def git_output(directory, *)
    Open3.capture2e(ProfileRepository::GIT, "-C", directory, *).first
  end

  before do
    world_environment.each { |key, value| set_environment_variable(key, value) }
    ProfileRepository.git(root, "init", "--quiet", "--bare", bare)
  end

  describe "into the default directory" do
    before { run_command_and_stop("dota local generate -y #{arguments}", fail_on_error: false) }

    it "writes no configuration, copies none of the gem's skills, keeps the schema copy out of git", :aggregate_failures do # rubocop:disable RSpec/ExampleLength
      expect(command).to have_exit_status(0)
      expect(File.stat(profile).mode & 0o777).to eq(0o700)
      expect(YAML.safe_load_file(File.join(profile, ".dot-agent.yml"))).to eq("schema_version" => 1, "type" => "personal-profile")
      expect(profile_files).to include("config/configuration.schema.json", "context/forbidden-identities.md", "src/skills/.gitkeep", "src/plugins/.gitkeep")
      expect(profile_files).not_to include("config/configuration.yml")
      expect(profile_files.grep(/SKILL\.md/)).to be_empty
      expect(File.read(File.join(profile, "config", "AGENTS.md"))).not_to include("## Tools this profile installs")
      expect(git_output(profile, "ls-files")).not_to include("configuration.schema.json")
      # keeps configuration backups out of git
      expect(File.read(File.join(profile, ".gitignore"))).to include("config/*.backup.on.*")
      expect(git_output(bare, "log", "--format=%s", "main")).to eq("Start my dot-agent profile\n")
      expect(stderr).to include("created ~/.config/dot-agent/profile")
      # names configure last
      expect(stderr.lines.last).to include("next: `dota configure`")
      # names no --profile for the default location
      expect(stderr).not_to include("--profile")
    end

    describe "and then configure" do
      before { run_command_and_stop("dota configure --flow curated", fail_on_error: false) }

      it { is_expected.to have_exit_status(0) }
    end

    describe "and then generate again" do
      before { run_command_and_stop("dota local generate -y #{bare}", fail_on_error: false) }

      it "changes nothing", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(command).to have_output(%r{~/\.config/dot-agent/profile is published to #{Regexp.escape(bare)} already; `dota local push`})
        expect(git_output(bare, "log", "--format=%s", "main")).to eq("Start my dot-agent profile\n")
      end
    end
  end

  describe "with no REPO" do
    let(:user) { "alan" }

    before do
      set_environment_variable("USER", user)
      run_command_and_stop("dota local generate", fail_on_error: false)
    end

    it "exits 0, says 'published the profile to'", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(stderr).to include("published the profile to git@github.com:alan-turing/dot-agent-alan.git (private)")
    end

    describe "when USER is empty" do
      let(:user) { "" }

      it { is_expected.to have_exit_status(64) }
      it { expect(stderr).to include("USER is not set", "`dota local generate NAME`") }
      it { expect(File).not_to exist(config_home) }
    end

    describe "when USER makes a name GitHub refuses" do
      let(:user) { "alan turing" }

      it { is_expected.to have_exit_status(64) }
      it { expect(stderr).to include("\"dot-agent-alan turing\" is not a repository name", "`dota local generate NAME`") }
      it { expect(File).not_to exist(config_home) }
    end
  end

  describe "--dry-run" do
    before { run_command_and_stop("dota local generate -y #{bare} --dry-run", fail_on_error: false) }

    it { is_expected.to have_exit_status(0) }
    it { expect(stderr).to include("dry run: nothing written", "config/configuration.schema.json", "push it to #{bare}") }
    it { expect(File).not_to exist(config_home) }
  end

  describe "with a DIRECTORY" do
    let(:elsewhere) { File.join(root, "my profile") }

    before { run_command_and_stop("dota local generate -y #{bare} '#{elsewhere}'", fail_on_error: false) }

    it "exits 0, checks the files", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(File).to exist(File.join(elsewhere, ".dot-agent.yml"))
      expect(File).not_to exist(profile)
      expect(stderr).to include("dota configure --profile #{elsewhere.shellescape}")
    end
  end

  describe "with a DIRECTORY and --profile" do
    before { run_command_and_stop("dota local generate -y #{bare} a --profile b", fail_on_error: false) }

    it { is_expected.to have_exit_status(64) }
    it { is_expected.to have_output(/pass one/) }
  end

  describe "into an empty directory" do
    before do
      FileUtils.mkdir_p(profile)
      run_command_and_stop("dota local generate -y #{bare}", fail_on_error: false)
    end

    it "exits 0, checks the files", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(File).to exist(File.join(profile, ".dot-agent.yml"))
    end
  end

  describe "over a symbolic link" do
    before do
      FileUtils.mkdir_p([File.dirname(profile), File.join(root, "target")])
      File.symlink(File.join(root, "target"), profile)
      run_command_and_stop("dota local generate -y #{bare}", fail_on_error: false)
    end

    it { is_expected.to have_exit_status(78) }
    it { expect(Dir.children(File.join(root, "target"))).to be_empty }
  end

  describe "without git" do
    let(:world_environment) { super().merge("PATH" => File.join(root, "empty-bin")) }

    before { run_command_and_stop("dota local generate -y #{bare}", fail_on_error: false) }

    it { is_expected.to have_exit_status(78) }
    it { expect(File).not_to exist(config_home) }
  end

  # A git that answers --version and `var` and fails init: the profile is a
  # git repository or it is nothing, so no half-made directory stays behind
  # to make the retry refuse.
  describe "when git init fails" do
    let(:fake_bin) { File.join(root, "fake-bin") }
    let(:world_environment) { super().merge("PATH" => "#{fake_bin}:/usr/bin:/bin") }

    before do
      FileUtils.mkdir_p(fake_bin)
      File.write(File.join(fake_bin, "git"), "#!/bin/sh\ncase \"$*\" in *init*dot-agent/profile*) echo 'init refused' >&2; exit 1 ;; esac\n" \
                                             "exec #{ProfileRepository::GIT} \"$@\"\n")
      File.chmod(0o755, File.join(fake_bin, "git"))
      run_command_and_stop("dota local generate -y #{bare}", fail_on_error: false)
    end

    it "exits 78, checks the files", :aggregate_failures do
      expect(command).to have_exit_status(78)
      expect(command).to have_output(/git init .* failed: init refused/)
      expect(File).not_to exist(profile)
    end
  end
end
