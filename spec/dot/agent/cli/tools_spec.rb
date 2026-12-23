# frozen_string_literal: true

require "fileutils"

RSpec.describe Dot::Agent::CLI::Tools, type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:marker) { File.join(home, "fake-agent") }
  let(:configuration) do
    <<~YAML
      agents:
        - name: fake-agent
          installer: touch "#{marker}"
          exists: test -f "#{marker}"
          update: touch "#{marker}-updated"
      executables:
        - name: fake-tool
          installer: touch "#{home}/fake-tool"
          exists: test -f "#{home}/fake-tool"
      sources: []
    YAML
  end
  let(:arguments) { "agents" }

  before do
    set_environment_variable("XDG_CONFIG_HOME", File.join(home, ".config"))
    install_profile(home, configuration) if configuration
    { "HOME" => home, "DOT_AGENT_ROOT" => expand_path("work") }.each { |name, value| set_environment_variable(name, value) }
    run_command_and_stop("dota #{arguments}", fail_on_error: false)
  end

  describe "agents, with no verb" do
    it { is_expected.to have_exit_status(0) }
    it { expect(command.stdout).to match(/^agents$.*fake-agent not installed/m) }
    it { expect(command.stderr).to be_empty }
    it { expect(File).not_to exist(marker) }
  end

  describe "agents list" do
    let(:arguments) { "agents list" }

    it { is_expected.to have_exit_status(0) }
    it { expect(command.stdout).to include("fake-agent not installed") }
    it { expect(File).not_to exist(marker) }
  end

  describe "executables list" do
    let(:arguments) { "executables list fake-tool" }

    it { is_expected.to have_exit_status(0) }
    it { expect(command.stdout).to match(/^executables$.*fake-tool not installed/m) }
  end

  # What the shipped configuration holds before anybody chooses, then a file without the block.
  { "agents" => ["no coding agents are listed yet in",
                 "`dota configure` asks which ones you use, unless you start from Minimal, Claude Code, Codex or Gemini Neon"],
    "executables" => ["no executables are listed yet in",
                      "`dota configure --flow manual` asks about each one in the complete configuration"] }.each do |kind, (empty, step)|
    ["list", "install", "update", "install fake-agent"].each do |verb|
      describe "#{kind} #{verb}, with nothing listed" do
        let(:arguments) { "#{kind} #{verb}" }
        let(:configuration) { "agents: []\nexecutables: []\nsources: []\n" }
        let(:said) { command.stdout + command.stderr }

        it { is_expected.to have_exit_status(0) }
        it { expect(said).to include("#{empty} ~/.config/dot-agent/profile/config/configuration.yml", "#{step}; `dota configure --edit` opens the file") }
        it { expect(said).not_to include("block") }

        context "without the block" do
          let(:configuration) { "sources: []\n" }

          it { is_expected.to have_exit_status(0) }
          it { expect(said).to include("~/.config/dot-agent/profile/config/configuration.yml has no #{kind}: block", step) }
        end
      end
    end
  end

  {
    "agents --reinstall" => /--reinstall goes with install/, "agents list --reinstall" => /--reinstall goes with install/,
    "agents update --reinstall" => /--reinstall goes with install/, "agents -n" => /list changes nothing/,
    "executables list --dry-run" => /list changes nothing/
  }.each do |line, message|
    describe line do
      let(:arguments) { line }

      it { is_expected.to have_exit_status(64) }
      it { expect(command.stderr).to match(message) }
      it { expect(command.stdout).to be_empty }
      it { expect(File).not_to exist("#{marker}-updated") }
    end
  end

  describe "agents install" do
    let(:arguments) { "agents install" }

    it { is_expected.to have_exit_status(0) }
    it { expect(File).to exist(marker) }
    it("reports its progress on STDERR") { expect(command.stderr).to include("fake-agent installed") }
    it { expect(command.stdout).to be_empty }
  end

  describe "agents install, with two names" do
    let(:arguments) { "agents install fake-agent second" }
    let(:configuration) do
      super().sub("executables:", <<~YAML.gsub(/^/, "  ") + "executables:")
        - name: second
          installer: touch "#{home}/second"
          exists: test -f "#{home}/second"
        - name: third
          installer: touch "#{home}/third"
      YAML
    end

    it { is_expected.to have_exit_status(0) }
    it { expect(Dir.children(home)).to include("fake-agent", "second") }
    it { expect(Dir.children(home)).not_to include("third") }
  end

  describe "agents install --dry-run" do
    let(:arguments) { "agents install -n" }

    it { is_expected.to have_output(/fake-agent would run/) }
    it { expect(File).not_to exist(marker) }
  end

  describe "agents update" do
    let(:arguments) { "agents update" }

    describe "when the agent is not installed" do
      it { is_expected.to have_output(/dota agents install fake-agent` first/) }
      it { expect(File).not_to exist("#{marker}-updated") }
    end

    describe "when the agent is installed" do
      let(:configuration) { super().sub(%(exists: test -f "#{marker}"), "exists: \"true\"") }

      it { is_expected.to have_exit_status(0) }
      it { expect(File).to exist("#{marker}-updated") }
    end
  end

  describe "agents install --reinstall, when the agent is already here" do
    let(:arguments) { "agents install --reinstall" }
    let(:configuration) { super().sub(%(exists: test -f "#{marker}"), "exists: \"true\"") }

    it { is_expected.to have_output(/fake-agent \(reinstalling\)/) }
    it { expect(File).to exist(marker) }
  end

  describe "executables install NAME" do
    let(:arguments) { "executables install fake-tool" }

    it { is_expected.to have_exit_status(0) }
    it { expect(File).to exist(File.join(home, "fake-tool")) }
    it { expect(File).not_to exist(marker) }
  end

  describe "agents install, when the installer fails" do
    let(:arguments) { "agents install" }
    let(:configuration) { super().sub(%(installer: touch "#{marker}"), "installer: exit 3") }

    it { is_expected.to have_exit_status(1) }
    it { is_expected.to have_output(/agents: fake-agent failed/) }
  end

  describe "with no configuration" do
    let(:configuration) { nil }
    let(:arguments) { "agents install -n" }

    it { is_expected.to have_exit_status(78) }
    it { expect(File).not_to exist(expand_path("work/configuration.yml")) }
  end

  describe "a name the block does not list" do
    let(:arguments) { "agents install nope" }

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output(/not listed under agents: nope/) }
  end

  describe "executables update of a named entry with no update: line" do
    let(:arguments) { "executables update fake-tool" }

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output(/executables: fake-tool has no update: line/) }
  end

  describe "an unknown verb" do
    let(:arguments) { "agents frob" }

    it { is_expected.to have_exit_status(64) }
    it { is_expected.to have_output(/unknown verb "frob", expected list, install, update; if "frob" is an entry, run `dota agents install frob`/) }
  end

  describe "the abstract base" do
    subject(:command) { described_class.new }

    it { expect { command.send(:kind) }.to raise_error(NotImplementedError, /must name its block/) }
  end
end
