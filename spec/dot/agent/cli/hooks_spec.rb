# frozen_string_literal: true

RSpec.describe Dot::Agent::CLI::Hooks, type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:settings) { File.join(home, ".claude", "settings.json") }
  let(:plugin) { File.join(home, ".pi", "agent", "extensions", "dota-hooks.ts") }
  let(:flags) { "" }
  let(:configuration) do
    <<~YAML
      agents:
        - name: claude
        - name: pi
      hooks:
        Stop:
          - hooks:
              - type: command
                command: check
    YAML
  end

  before do
    install_profile(home, configuration)
    { "HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config"), "CLAUDE_DIR" => File.join(home, ".claude"),
      "DOT_AGENT_ROOT" => expand_path("work"), "PI_CODING_AGENT_DIR" => "" }.each { |name, value| set_environment_variable(name, value) }
    run_command_and_stop("dota hooks #{flags}", fail_on_error: false)
  end

  it { is_expected.to have_exit_status(0) }
  it { expect(File).to exist(settings) }
  it { expect(File).not_to exist(plugin) }
  it { expect(command.stdout).to be_empty }

  describe "--typescript" do
    let(:flags) { "pi --typescript" }

    it { is_expected.to have_exit_status(0) }
    it { expect(File).to exist(plugin) }
    it { expect(File).not_to exist(settings) }
  end

  describe "--dry-run" do
    let(:flags) { "-n" }

    it { is_expected.to have_output(/dry run: nothing written/) }
    it { expect(File).not_to exist(settings) }
    it { expect(File).not_to exist(expand_path("work")) }
  end

  describe "an agent that is not configured" do
    let(:flags) { "codex" }

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output(/not listed under agents: codex/) }
  end

  describe "an agent named twice on the command line" do
    let(:flags) { "claude claude" }

    it { is_expected.to have_exit_status(0) }
    it { expect(JSON.parse(File.read(settings)).dig("hooks", "Stop").size).to eq(1) }
  end

  describe "an agent the configuration lists twice" do
    let(:configuration) { super().sub("- name: pi", "- name: claude") }

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output(/agents: claude named more than once/) }
    it { expect(File).not_to exist(settings) }
    it { expect(File).not_to exist(expand_path("work")) }
  end

  describe "an event with a typo" do
    let(:configuration) { super().sub("Stop", "Stpo") }

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output(/did you mean Stop\?/) }
  end
end
