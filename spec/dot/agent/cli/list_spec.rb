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

  describe "when no configuration exists yet" do
    let(:configuration) { nil }

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output(/dota local generate/) }
    it { expect(File).not_to exist(expand_path("work/configuration.yml")) }
  end
end
