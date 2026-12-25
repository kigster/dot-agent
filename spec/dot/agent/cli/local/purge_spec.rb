# frozen_string_literal: true

require "fileutils"
require_relative "../../../../support/fake_agents"

# `dota local purge` from the command line, where nobody is at a terminal, so
# nothing can be removed. What it removes after a yes is in purge_spec.rb.
RSpec.describe "dota local purge", type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:bin) { expand_path("bin") }

  before do
    FakeAgents.install(bin, "claude", listing: '[{"id":"demo@market","scope":"user"}]')
    { "HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config"), "CODEX_HOME" => File.join(home, ".codex"),
      "DOT_AGENT_ROOT" => File.join(home, ".local/share/dot-agent"), "AGENTS_DIR" => File.join(home, ".agents"),
      "CLAUDE_DIR" => File.join(home, ".claude"), "PATH" => bin }.each { |name, value| set_environment_variable(name, value) }
    install_profile(home, "agents: [{name: claude}]\nsources: []\n")
    FileUtils.mkdir_p(File.join(home, ".claude/skills/mine"))
    File.write(File.join(home, ".claude/skills/mine/SKILL.md"), "---\nname: mine\n---\n")
    run_command_and_stop("dota local purge #{flags}", fail_on_error: false)
  end

  after { expect(File).to exist(File.join(home, ".claude/skills/mine/SKILL.md")) } # rubocop:disable RSpec/ExpectInHook

  describe "without a flag" do
    let(:flags) { "" }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stderr).to include("--reset-my-environment is the only way", "dota local gather") }
    it("asks no agent anything") { expect(FakeAgents.calls(bin)).to be_empty }
  end

  describe "with --backup alone" do
    let(:flags) { "--backup" }

    it { is_expected.to have_exit_status(64) }
  end

  describe "with the flag, and nobody at a terminal" do
    let(:flags) { "--reset-my-environment" }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stderr).to include("never runs unattended") }
  end

  describe "with --dry-run" do
    let(:flags) { "-n" }

    it "writes nothing to STDOUT, only lists the marketplace plugins", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(command.stderr).to include("~/.claude/skills/mine", "demo@market")
      expect(command.stdout).to be_empty
      expect(FakeAgents.calls(bin)).to contain_exactly(a_string_starting_with("claude plugin list"))
    end
  end

  %w[--yes -y --force].each do |flag|
    describe "with #{flag}" do
      let(:flags) { "--reset-my-environment #{flag}" }

      it("does not know it") { is_expected.not_to have_exit_status(0) }
    end
  end
end
