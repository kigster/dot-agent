# frozen_string_literal: true

require "fileutils"

RSpec.describe Dot::Agent::CLI::Refresh, type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:agents) { File.join(home, ".agents") }
  let(:work) { expand_path("work") }
  let(:configuration) { "sources: []\n" }
  # Whether an install already made ~/.agents/AGENTS.md.
  let(:installed_agents_md) { true }

  before do
    FileUtils.mkdir_p(agents)
    File.write(File.join(agents, "AGENTS.md"), "# Agents\n") if installed_agents_md
    if configuration
      set_environment_variable("XDG_CONFIG_HOME", File.join(home, ".config"))
      install_profile(home, configuration)
    end
    { "HOME" => home, "AGENTS_DIR" => agents, "CLAUDE_DIR" => File.join(home, ".claude"), "DOT_AGENT_ROOT" => work,
      "CODEX_HOME" => File.join(home, ".codex"), "XDG_CONFIG_HOME" => File.join(home, ".config") }
      .each { |name, value| set_environment_variable(name, value) }
    run_command_and_stop("dota refresh", fail_on_error: false)
  end

  describe "when the configuration lists no sources" do
    it { is_expected.to have_exit_status(0) }
    it { expect(Dir).to exist(File.join(agents, "skills")) }
    it { expect(File).to be_symlink(File.join(home, ".claude", "CLAUDE.md")) }
    it { expect(File).to be_symlink(File.join(home, ".config", "agents", "AGENTS.md")) }
  end

  # A refresh before the first install made AGENTS.md: the skills still
  # refresh and link, the instructions wait.
  describe "when no install has made AGENTS.md yet" do
    let(:installed_agents_md) { false }

    it { is_expected.to have_exit_status(0) }
    it { expect(File).to be_symlink(File.join(home, ".claude", "skills")) }
    it { expect(File).not_to exist(File.join(home, ".claude", "CLAUDE.md")) }
    it { is_expected.to have_output(/run `dota install --agents-md`/) }
  end

  # refresh replaces nothing it did not copy: a hand-made skill survives it.
  describe "when ~/.agents/skills holds a skill somebody made by hand" do
    let(:existing_skill) { File.join(agents, "skills", "userown", "SKILL.md") }

    before do
      run_command_and_stop("dota refresh", fail_on_error: false)
      FileUtils.mkdir_p(File.dirname(existing_skill))
      File.write(existing_skill, "mine\n")
      run_command_and_stop("dota refresh", fail_on_error: false)
    end

    it { is_expected.to have_exit_status(0) }
    it { expect(File.read(existing_skill)).to eq("mine\n") }
  end

  describe "when there is no configuration yet" do
    let(:configuration) { nil }

    it { is_expected.to have_exit_status(78) }
    it { expect(File).not_to exist(File.join(work, "configuration.yml")) }
    it { expect(File).not_to exist(File.join(home, ".claude", "CLAUDE.md")) }
  end

  describe "when the configuration is invalid" do
    let(:configuration) { "sources:\n  - name: x\n    type: nonsense\n" }

    it { is_expected.to have_exit_status(78) }
  end
end
