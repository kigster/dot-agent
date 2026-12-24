# frozen_string_literal: true

require_relative "../../../support/generated_plugin"

RSpec.describe "the plugin for Pi" do # rubocop:disable RSpec/DescribeClass
  include_context "with a generated plugin"

  let(:agent) { "pi" }

  describe "a new session" do
    let(:event) { "SessionStart" }
    let(:matcher) { "clear" }
    let(:body) { "echo welcome" }
    let(:steps) { [["session_start", { "reason" => "new" }], ["session_start", { "reason" => "reload" }]] }

    it("runs under Claude Code's name for it") { expect(run["effects"]).to eq([%w[sendMessage welcome]]) }
  end

  describe "the end of one" do
    let(:event) { "SessionEnd" }
    let(:steps) { [["session_shutdown", { "reason" => "quit" }], ["session_shutdown", { "reason" => "reload" }]] }

    it { expect(seen).to contain_exactly(include("reason" => "prompt_input_exit")) }
  end

  describe "a prompt" do
    let(:event) { "UserPromptSubmit" }
    let(:body) { "echo remember" }
    let(:steps) { [["input", { "text" => "hi", "source" => "interactive" }], ["before_agent_start", {}], ["before_agent_start", {}]] }

    it("carries the context a hook adds") { expect(answers).to match([{ "action" => "continue" }, { "message" => include("content" => "remember") }, nil]) }

    describe "from an extension" do
      let(:steps) { [["input", { "text" => "hi", "source" => "extension" }]] }

      it { expect(seen).to be_empty }
    end

    describe "sent while Pi works" do
      let(:steps) { [["input", { "text" => "hi", "source" => "interactive", "streamingBehavior" => "steer" }]] }

      it { expect(run["effects"]).to eq([%w[sendMessage remember]]) }
    end

    describe "that a hook blocks" do
      let(:body) { "echo no >&2; exit 2" }

      it { expect(answers.first).to eq("action" => "handled") }
      it { expect(run["effects"]).to eq([%w[notify no]]) }
    end
  end

  describe "a failed call" do
    let(:event) { "PostToolUseFailure" }
    let(:body) { "echo hint >&2; exit 2" }
    let(:steps) { [["tool_result", { "toolCallId" => "1", "toolName" => "read", "input" => { "path" => "a" }, "isError" => true, "content" => [{ "type" => "text", "text" => "gone" }] }]] }

    it { expect(answer["content"].map { it["text"] }).to eq(%w[gone hint]) }
    it { expect(seen.first).to include("error" => "gone", "tool_input" => { "path" => "a", "file_path" => File.join(home, "a") }) }
  end

  describe "a hook that never lets the agent stop" do
    let(:event) { "Stop" }
    let(:body) { "echo more >&2; exit 2" }
    let(:steps) { Array.new(9) { ["agent_before_settle", { "entries" => [] }] } }

    it "is heard eight times", :aggregate_failures do
      expect(answers.count { it&.fetch("continue") }).to eq(8)
      expect(answers.first["entries"]).to contain_exactly(include("type" => "custom_message", "content" => "more"))
    end

    describe "after an API error" do
      let(:steps) { [["agent_end", { "messages" => [{ "role" => "assistant", "stopReason" => "error", "content" => [] }] }], super().first] }

      it("does not run") { expect(answers).to eq([nil, nil]) }
    end

    describe "but says to stop" do
      let(:body) { %(echo '{"continue": false, "decision": "block", "reason": "more"}') }

      it { expect(answers.first).to be_nil }
    end
  end

  describe "compaction" do
    let(:event) { "PreCompact" }
    let(:matcher) { "auto" }
    let(:body) { "echo not now >&2; exit 2" }
    let(:steps) { [["session_before_compact", { "reason" => "threshold" }], ["session_before_compact", { "reason" => "manual" }]] }

    it { expect(answers).to eq([{ "cancel" => true }, nil]) }

    describe "once it is done" do
      let(:section) { %w[PostCompact SessionStart].to_h { [it, [{ "hooks" => [handler] }]] } }
      let(:body) { "echo again" }
      let(:steps) { [["session_compact", { "reason" => "overflow", "compactionEntry" => { "summary" => "short" } }]] }

      it { expect(seen).to match([include("trigger" => "auto", "compact_summary" => "short"), include("source" => "compact")]) }
      it { expect(run["effects"]).to eq([%w[sendMessage again]]) }
    end
  end
end
