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
      expect(command.stdout).to include("none yet — run `dota configure` to write ~/.config/dot-agent/profile/config/configuration.yml", "nothing installed yet")
      expect(File).not_to exist(config_file)
    end
  end

  describe "when only the skills about dota are installed" do
    let(:configuration) { "agents: []\n" }

    before do
      FileUtils.mkdir_p(File.join(home, ".claude"))
      run_command_and_stop("dota agents install")
      run_command_and_stop("dota list")
    end

    it("counts them as dota's own") { expect(command.stdout).to match(/^  dota itself\s+#{Dot::Agent::OwnSkills::NAMES.size}$/) }
  end

  describe "when no profile exists yet" do
    let(:configuration) { nil }

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output(/dota local generate/) }
    it { expect(File).not_to exist(expand_path("work/configuration.yml")) }
  end
end
