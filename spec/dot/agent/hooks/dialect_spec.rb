# frozen_string_literal: true

RSpec.describe Dot::Agent::Hooks::Dialect do
  subject(:translation) { dialect.translate(Dot::Agent::Hooks.parse(section)) }

  let(:dialect) { described_class::CODEX }
  let(:handler) { { "type" => "command", "command" => "x" } }
  let(:event) { "PreToolUse" }
  let(:matcher) { "Bash" }
  let(:section) { { event => [{ "matcher" => matcher, "hooks" => [handler] }] } }
  let(:handlers) { translation.first.map(&:handler) }
  let(:notes) { translation.last }

  describe "a hook the agent runs as it is" do
    it { expect(handlers).to eq([handler]) }
    it { expect(notes).to be_empty }
  end

  describe "the same hook twice" do
    let(:section) { { event => [{ "hooks" => [handler, handler] }] } }

    it { expect(handlers).to eq([handler]) }
  end

  { { "if" => "Bash(git *)" } => /left out, it has no if:/,
    { "args" => ["-x"] } => /left out, it has no args:/,
    { "shell" => "powershell" } => /left out, it runs no PowerShell/ }.each do |setting, note|
    describe "a hook with #{setting}, which Codex lacks" do
      let(:handler) { super().merge(setting) }

      it { expect(handlers).to be_empty }
      it { expect(notes).to contain_exactly(note) }
    end
  end

  describe "a hook with settings Codex can do without" do
    let(:handler) { super().merge("onFailure" => "block", "asyncRewake" => true, "shell" => "bash", "timeout" => 9) }

    it { expect(handlers).to eq([{ "type" => "command", "command" => "x", "timeout" => 9 }]) }
    it { expect(notes).to contain_exactly(/installed without onFailure, asyncRewake/) }
  end

  describe "a slow hook on an event Codex cuts short" do
    let(:event) { "SessionEnd" }
    let(:handler) { super().merge("timeout" => 9) }

    it { expect(handlers).to eq([{ "type" => "command", "command" => "x", "timeout" => 3 }]) }
    it { expect(notes).to contain_exactly(/timeout cut to 3 seconds/) }
  end

  describe "a list of tools with commas, where the agent reads regular expressions" do
    let(:matcher) { "Bash, Edit" }

    it { expect(translation.first.map(&:matcher)).to eq(["Bash|Edit"]) }
  end

  describe "a handler type the agent does not run" do
    let(:handler) { { "type" => "prompt", "prompt" => "Is it safe?" } }

    it { expect(notes).to contain_exactly("PreToolUse(Bash) prompt Is it safe?: left out, it runs no prompt hooks on PreToolUse") }
  end

  describe "an MCP tool" do
    let(:handler) { { "type" => "mcp_tool", "server" => "s", "tool" => "t" } }

    it { expect(handlers).to eq([handler]) }

    describe "at the end of a Codex session" do
      let(:event) { "SessionEnd" }

      it { expect(notes).to contain_exactly(%r{\ASessionEnd\(Bash\) s/t: left out, it runs no mcp_tool hooks on SessionEnd}) }
    end
  end

  describe "Claude Code, whose events differ in the types they run" do
    let(:dialect) { described_class::CLAUDE }
    let(:event) { "SessionStart" }
    let(:handler) { { "type" => "http", "url" => "https://alan:secret@example.com/x?token=abc" } }

    it("hides what a URL may keep secret") { expect(notes).to contain_exactly(%r{ https://example\.com/x\?…: left out, it runs no http hooks}) }
  end

  describe "an event only Codex has" do
    let(:dialect) { described_class::CLAUDE }
    let(:event) { "PreModelRequest" }

    it { expect(notes).to contain_exactly(/it has no PreModelRequest event/) }
  end
end
