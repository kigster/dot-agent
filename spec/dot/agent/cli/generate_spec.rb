# frozen_string_literal: true

require "fileutils"
require "yaml"

RSpec.describe Dot::Agent::CLI::Generate, type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:config_home) { File.join(home, ".config") }
  let(:profile) { File.join(config_home, "dot-agent", "profile") }
  let(:configuration) { YAML.safe_load_file(File.join(profile, "config", "configuration.yml")) }
  let(:instructions) { File.read(File.join(profile, "config", "AGENTS.md")) }
  let(:flags) { "--flow curated" }

  # @return [Array<String>] every file in the profile, outside its .git
  def profile_files
    Dir.glob("**/*", File::FNM_DOTMATCH, base: profile).reject { it.start_with?(".git/") || it == ".git" }
       .select { File.file?(File.join(profile, it)) }.sort
  end

  # @param name [String]
  # @param body [String]
  # @return [String] the file's path
  def answers(name, body) = expand_path(name).tap { File.write(it, body) }

  before do
    FileUtils.mkdir_p(home)
    { "HOME" => home, "XDG_CONFIG_HOME" => config_home, "DOT_AGENT_ROOT" => expand_path("work"),
      "AGENTS_DIR" => File.join(home, ".agents"), "CLAUDE_DIR" => File.join(home, ".claude"),
      "CODEX_HOME" => File.join(home, ".codex") }.each { |name, value| set_environment_variable(name, value) }
  end

  describe "the curated flow" do
    before { run_command_and_stop("dota generate #{flags}", fail_on_error: false) }

    it { is_expected.to have_exit_status(0) }
    it { expect(File.stat(profile).mode & 0o777).to eq(0o700) }
    it { expect(File).to be_directory(File.join(profile, ".git")) }
    it { expect(YAML.safe_load_file(File.join(profile, ".dot-agent.yml"))).to eq("schema_version" => 1, "type" => "personal-profile") }
    it { expect(configuration).to eq(YAML.safe_load_file(Dot::Agent::Paths.default.example_config)) }
    it { expect(File.read(File.join(profile, "config", "configuration.yml"))).to start_with("# yaml-language-server: $schema=./configuration.schema.json") }
    it { expect(profile_files).to include("config/configuration.schema.json", "context/forbidden-identities.md", "src/skills/.gitkeep", "src/plugins/.gitkeep") }
    it("copies none of the gem's skills") { expect(profile_files.grep(/SKILL\.md/)).to be_empty }
    it("keeps the schema copy out of git") { expect(File.read(File.join(profile, ".gitignore"))).to include("config/configuration.schema.json") }
    it { expect(instructions).to include("## Tools this profile installs", "alock acquire", "openlanes") }
    it { is_expected.to have_output(%r{created ~/\.config/dot-agent/profile}) }
    it { is_expected.to have_output(/dota configure$/) }
    it("names no config edit") { expect(command.output).not_to include("config edit") }
    it { is_expected.to have_output(/dota install --dry-run/) }
    it("names no --profile for the default location") { expect(command.output).not_to include("--profile") }

    describe "and then config validate" do
      before { run_command_and_stop("dota config validate", fail_on_error: false) }

      it { is_expected.to have_exit_status(0) }
    end

    describe "and then generate again" do
      before { run_command_and_stop("dota generate --flow minimal", fail_on_error: false) }

      it { is_expected.to have_exit_status(78) }
      it { is_expected.to have_output(/already exists; generate never writes over it/) }
      it("leaves the first one") { expect(configuration.fetch("sources")).not_to be_empty }
    end
  end

  describe "the minimal flow" do
    let(:flags) { "--flow minimal" }

    before { run_command_and_stop("dota generate #{flags}", fail_on_error: false) }

    it { is_expected.to have_exit_status(0) }
    it { expect(configuration).to include("sources" => [], "executables" => [], "agents" => []) }
    it { expect(instructions).not_to include("## Tools this profile installs") }
  end

  describe "the custom flow with nobody at a terminal" do
    before { run_command_and_stop("dota generate --flow custom", fail_on_error: false) }

    it { is_expected.to have_exit_status(64) }
    it { is_expected.to have_output(/nobody at a terminal/) }
    it { expect(File).not_to exist(profile) }
  end

  describe "no flow and nobody at a terminal" do
    before { run_command_and_stop("dota generate", fail_on_error: false) }

    it { is_expected.to have_exit_status(64) }
    it { expect(File).not_to exist(config_home) }
  end

  describe "--yes" do
    before { run_command_and_stop("dota generate --yes", fail_on_error: false) }

    it { is_expected.to have_exit_status(0) }
    it { expect(configuration.fetch("sources").map { it["name"] }).to include("bundled", "google-cloud-data") }
  end

  describe "the custom flow from an answers file" do
    let(:file) { answers("answers.yml", "flow: custom\nbundled: true\ngoogle-cloud-data: false\nprivate-skills: true\nprivate-plugins: false\nexecutables: false\n") }

    before { run_command_and_stop("dota generate --answers #{file}", fail_on_error: false) }

    it { is_expected.to have_exit_status(0) }
    it { expect(configuration.fetch("sources").map { it["name"] }).to eq(%w[bundled private-skills]) }
    it { expect(configuration.fetch("executables")).to eq([]) }
  end

  describe "an answers file holding a whole configuration" do
    let(:file) { answers("mine.yml", "sources:\n  - name: mine\n    type: skills\n    local: src/skills\n") }

    before { run_command_and_stop("dota generate --answers #{file}", fail_on_error: false) }

    it { is_expected.to have_exit_status(0) }
    it { expect(configuration).to eq("sources" => [{ "name" => "mine", "type" => "skills", "local" => "src/skills" }]) }
  end

  describe "an answers file holding a configuration that breaks the schema" do
    let(:file) { answers("bad.yml", "sources:\n  - name: mine\n    type: skills\n    local: ../elsewhere\n") }

    before { run_command_and_stop("dota generate --answers #{file}", fail_on_error: false) }

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output(/breaks the schema/) }
    it { expect(File).not_to exist(profile) }
  end

  describe "an answers file that is not a mapping" do
    let(:file) { answers("list.yml", "- curated\n") }

    before { run_command_and_stop("dota generate --answers #{file}", fail_on_error: false) }

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output(/expected a mapping of answers/) }
  end

  describe "an answers file that is missing" do
    before { run_command_and_stop("dota generate --answers #{expand_path("nowhere.yml")}", fail_on_error: false) }

    it { is_expected.to have_exit_status(78) }
    it { expect(File).not_to exist(profile) }
  end

  describe "--dry-run" do
    before { run_command_and_stop("dota generate --flow curated --dry-run", fail_on_error: false) }

    it { is_expected.to have_exit_status(0) }
    it { is_expected.to have_output(/dry run: nothing written/) }
    it { is_expected.to have_output(%r{config/configuration\.yml}) }
    it { expect(File).not_to exist(config_home) }
  end

  describe "--directory" do
    let(:elsewhere) { expand_path("my profile") }

    before { run_command_and_stop("dota generate --flow minimal --directory '#{elsewhere}'", fail_on_error: false) }

    it { is_expected.to have_exit_status(0) }
    it { expect(File).to exist(File.join(elsewhere, ".dot-agent.yml")) }
    it { expect(File).not_to exist(profile) }
    it { is_expected.to have_output(/dota install --profile .*my\\ profile/) }
  end

  describe "--directory and --profile together" do
    before { run_command_and_stop("dota generate --flow minimal --directory a --profile b", fail_on_error: false) }

    it { is_expected.to have_exit_status(64) }
    it { is_expected.to have_output(/pass one/) }
  end

  describe "into an empty directory" do
    before do
      FileUtils.mkdir_p(profile)
      run_command_and_stop("dota generate --flow minimal", fail_on_error: false)
    end

    it { is_expected.to have_exit_status(0) }
    it { expect(File).to exist(File.join(profile, ".dot-agent.yml")) }
  end

  describe "over a symbolic link" do
    before do
      FileUtils.mkdir_p([File.dirname(profile), expand_path("target")])
      File.symlink(expand_path("target"), profile)
      run_command_and_stop("dota generate --flow minimal", fail_on_error: false)
    end

    it { is_expected.to have_exit_status(78) }
    it { expect(Dir.children(expand_path("target"))).to be_empty }
  end

  describe "without git" do
    before do
      set_environment_variable("PATH", expand_path("empty-bin"))
      run_command_and_stop("dota generate --flow minimal", fail_on_error: false)
    end

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output(/generate needs git/) }
    it { expect(File).not_to exist(config_home) }
  end

  # A git that answers --version and fails init: the profile is a git
  # repository or it is nothing, so no half-made directory stays behind to
  # make the retry refuse.
  describe "when git init fails" do
    before do
      bin = expand_path("fake-bin")
      FileUtils.mkdir_p(bin)
      File.write(File.join(bin, "git"), "#!/bin/sh\n[ \"$1\" = --version ] && exit 0\necho 'init refused' >&2\nexit 1\n")
      File.chmod(0o755, File.join(bin, "git"))
      set_environment_variable("PATH", "#{bin}:/usr/bin:/bin")
      run_command_and_stop("dota generate --flow minimal", fail_on_error: false)
    end

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output(/git init .* failed: init refused/) }
    it { expect(File).not_to exist(profile) }
  end
end
