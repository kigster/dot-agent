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
    let(:handler) { super().merge("onFailure" => "continue", "asyncRewake" => true, "shell" => "bash", "timeout" => 9) }

    it { expect(handlers).to eq([{ "type" => "command", "command" => "x", "timeout" => 9, "onFailure" => "continue" }]) }
    it { expect(notes).to contain_exactly(/installed without asyncRewake, which Codex does not have/) }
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

    describe "and spaces around the bars" do
      let(:matcher) { "Bash | Edit" }

      it { expect(translation.first.map(&:matcher)).to eq(["Bash|Edit"]) }
    end
  end

  describe "a hook whose failure blocks" do
    let(:handler) { super().merge("onFailure" => "block") }

    it("stays as it is in Codex") { expect(translation).to match([[have_attributes(handler:)], []]) }

    describe "on an event where Codex would skip it for that" do
      let(:event) { "PreModelRequest" }

      it { expect(handlers).to eq([handler.except("onFailure")]) }
      it { expect(notes).to contain_exactly(/its onFailure: block does nothing: if this hook crashes or times out, Codex goes on/) }
    end

    describe "and that runs in the background, which Codex would skip" do
      let(:handler) { super().merge("async" => true) }

      it { expect(handlers).to eq([handler.except("onFailure")]) }
      it { expect(notes).to contain_exactly(/a hook that runs in the background \(async\) blocks nothing/) }
    end
  end

  describe "a matcher with a lookahead, which Codex cannot read" do
    let(:matcher) { "^(?!Read$)" }

    it { expect(handlers).to be_empty }
    it { expect(notes).to contain_exactly(/left out, its regular expressions have no lookahead/) }
  end

  describe "Grok" do
    let(:dialect) { described_class::GROK }
    let(:handler) { super().merge("args" => ["-x"], "timeout" => 5, "onFailure" => "block") }

    it("reads args and onFailure") { expect(translation).to match([[have_attributes(handler:)], []]) }

    describe "on an event whose failures it never blocks" do
      let(:event) { "PostToolUse" }

      it { expect(handlers).to eq([handler.except("onFailure")]) }
      it { expect(notes).to contain_exactly(/its onFailure: block does nothing.*Grok goes on/) }
    end

    describe "with an HTTP hook" do
      let(:handler) { { "type" => "http", "url" => "https://example.com", "timeout" => 5, "onFailure" => "block" } }

      it { expect(translation).to match([[have_attributes(handler:)], []]) }
    end

    describe "with a guard that sets no timeout" do
      let(:handler) { { "type" => "command", "command" => "x" } }

      it { expect(notes).to contain_exactly("PreToolUse(Bash) x: no timeout: is set, so Grok waits 5 seconds and then lets the call through") }
    end

    describe "with a lookahead" do
      let(:matcher) { "^(?!Read$)" }

      it { expect(handlers).to eq([handler]) }
      it { expect(notes).to contain_exactly(/Grok tests this matcher against its own tool names alone/) }
    end

    describe "with a session start it never has" do
      let(:event) { "SessionStart" }
      let(:matcher) { "startup|resume" }

      it { expect(notes).to contain_exactly(/left out, its SessionStart is only ever new or load/) }
    end

    describe "with a session start it has" do
      let(:event) { "SessionStart" }
      let(:matcher) { "^(startup|new)$" }
      let(:handler) { super().except("onFailure") }

      it { expect(translation).to match([[have_attributes(matcher:)], []]) }
    end
  end

  describe "what Grok does with the hooks in Claude Code's file" do
    subject(:notes) { described_class::GROK.overheard(Dot::Agent::Hooks.parse(section)) }

    let(:handler) { super().merge("timeout" => 5) }

    it("says nothing when it runs them as they are") { expect(notes).to be_empty }

    { { "if" => "Bash(git *)" } => /skipped by Grok, it has no if:/,
      { "shell" => "powershell" } => /skipped by Grok, it runs no PowerShell/,
      { "async" => true } => /run by Grok without async/ }.each do |setting, note|
      describe "with #{setting}" do
        let(:handler) { super().merge(setting) }

        it { expect(notes).to contain_exactly(note) }
      end
    end

    describe "with HTTP headers" do
      let(:handler) { { "type" => "http", "url" => "https://example.com", "timeout" => 5, "headers" => { "A" => "b" } } }

      it { expect(notes).to contain_exactly(/run by Grok without headers/) }
    end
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
