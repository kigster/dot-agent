# frozen_string_literal: true

require "fileutils"

RSpec.describe Dot::Agent::CLI::List, type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:configuration) { "sources:\n  - name: up\n    type: skills\n    repo: https://example.invalid/up\n" }

  before do
    set_environment_variable("XDG_CONFIG_HOME", File.join(home, ".config"))
    install_profile(home, configuration) if configuration
    { "HOME" => home, "DOT_AGENT_ROOT" => expand_path("work") }.each { |name, value| set_environment_variable(name, value) }
    run_command_and_stop("dota list", fail_on_error: false)
  end

  it { is_expected.to have_exit_status(0) }
  it { expect(command.stdout).to include("Configured sources").and include("[not cloned]") }
  it { expect(command.stdout).to include("nothing installed yet") }

  describe "when an agent is a number" do
    let(:configuration) { "agents: [.nan]\n" }

    it { is_expected.to have_exit_status(78) }
    it { expect(command.stderr).to include("agents: entry 1 must be a mapping with a `name:`, got NaN") }
  end

  describe "when the profile has no configuration yet" do
    let(:config_file) { File.join(home, ".config", "dot-agent", "profile", "config", "configuration.yml") }

    before do
      FileUtils.rm_f(config_file)
      run_command_and_stop("dota list", fail_on_error: false)
    end

    it "says so, and how to write one", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(command.stdout).to include("none: there is no ~/.config/dot-agent/profile/config/configuration.yml — run `dota configure` to write one", "nothing installed yet")
      expect(File).not_to exist(config_file)
    end
  end

  describe "when the configuration is there and is no file" do
    before do
      file = File.join(home, ".config", "dot-agent", "profile", "config", "configuration.yml")
      FileUtils.rm_f(file)
      FileUtils.mkdir_p(file)
      run_command_and_stop("dota list", fail_on_error: false)
    end

    it { is_expected.to have_exit_status(78) }
  end

  describe "when a source brings a skill under a name of dota's own" do
    let(:configuration) { "sources:\n  - name: mine\n    type: skills\n    local: src/skills\n" }
    let(:profile) { File.join(home, ".config", "dot-agent", "profile") }
    let(:skill) { File.join(profile, "src", "skills", "dot-agent") }
    let(:gem_skills) { Dot::Agent::OwnSkills::NAMES.size - 1 }

    before do
      FileUtils.mkdir_p([skill, File.join(home, ".claude")])
      File.write(File.join(skill, "SKILL.md"), "---\nname: dot-agent\ndescription: mine\n---\n")
      run_command_and_stop("dota install --no-executables")
    end

    it "counts each skill once, with or without the configuration", :aggregate_failures do
      run_command_and_stop("dota list")
      expect(last_command_started.stdout).to match(/^  dota itself\s+#{gem_skills}$/).and match(/^  mine\s+1$/)
      FileUtils.rm(File.join(profile, "config", "configuration.yml"))
      run_command_and_stop("dota list")
      expect(last_command_started.stdout).to include("none: there is no").and match(/^  dota itself\s+#{gem_skills}$/)
    end

    it "counts no folder that dota did not install" do
      FileUtils.rm(File.join(home, ".agents", ".dot-agent-installed.csv"))
      run_command_and_stop("dota list")
      expect(last_command_started.stdout).not_to include("dota itself")
    end

    it "says what is wrong with a damaged install record", :aggregate_failures do
      File.write(File.join(home, ".agents", ".dot-agent-installed.csv"), "nonsense")
      run_command_and_stop("dota list", fail_on_error: false)
      expect(last_command_started).to have_exit_status(78)
      expect(last_command_started.stderr).to include("is not an install record dota wrote")
    end
  end

  describe "when no profile exists yet" do
    let(:configuration) { nil }

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output(/dota local generate/) }
    it { expect(File).not_to exist(expand_path("work/configuration.yml")) }
  end
end
