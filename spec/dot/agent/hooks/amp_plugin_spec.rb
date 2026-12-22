# frozen_string_literal: true

require_relative "../../../support/generated_plugin"

RSpec.describe "the plugin for Amp" do # rubocop:disable RSpec/DescribeClass
  include_context "with a generated plugin"

  let(:agent) { "amp" }

  describe "an edit of two files" do
    let(:steps) { [["tool.call", { "toolUseID" => "1", "tool" => "apply_patch", "input" => { "files" => ["/a", "/b"] } }]] }

    it { expect(seen.map { it.values_at("tool_name").first }).to eq(%w[Edit Edit]) }
  end

  describe "a profile without a PreToolUse hook" do
    let(:event) { "Stop" }
    let(:steps) { [["tool.call", { "toolUseID" => "1", "tool" => "Read", "input" => {} }]] }

    it("gives no answer in Amp's place") { expect(answer).to eq("unheard") }
  end

  describe "a call the plugin cannot read" do
    let(:steps) { [["tool.call", { "toolUseID" => "1", "tool" => "apply_patch", "input" => { "files" => 1 } }]] }

    it { expect(answer).to include("action" => "reject-and-continue", "message" => /could not judge this call/) }
  end

  describe "a failed call" do
    let(:event) { "PostToolUseFailure" }
    let(:body) { "echo hint >&2; exit 2" }
    let(:steps) { [["tool.result", { "toolUseID" => "1", "tool" => "Read", "input" => {}, "status" => "error", "error" => "gone" }]] }

    it { expect(answer).to include("status" => "error", "error" => "gone\n\nhint") }
  end

  describe "a cancelled call" do
    let(:event) { "PostToolUse" }
    let(:steps) { [["tool.result", { "toolUseID" => "1", "tool" => "Read", "input" => {}, "status" => "cancelled" }]] }

    it { expect(seen).to be_empty }
  end

  describe "the start of a session" do
    let(:event) { "SessionStart" }
    let(:body) { "echo welcome" }
    let(:steps) { [["session.start", {}], ["agent.start", { "message" => "hi" }], ["agent.start", { "message" => "again" }]] }

    it("gives its context to the first prompt only") { expect(answers).to eq([nil, { "message" => { "content" => "welcome", "display" => false } }, {}]) }
  end

  describe "a blocked prompt" do
    let(:event) { "UserPromptSubmit" }
    let(:body) { "echo no >&2; exit 2" }
    let(:steps) { [["agent.start", { "message" => "hi" }]] }

    it { expect(run["effects"]).to eq([%w[notify no], ["cancel"]]) }
  end

  describe "a hook that keeps the agent working" do
    let(:section) { %w[Stop UserPromptSubmit].to_h { [it, [{ "hooks" => [handler] }]] } }
    let(:reply) { [{ "role" => "assistant", "content" => [{ "type" => "text", "text" => "done" }] }] }
    let(:steps) { [["agent.end", { "status" => "done", "messages" => reply }], ["agent.start", { "message" => "more" }], ["agent.end", { "status" => "done", "messages" => reply }]] }
    let(:body) { "echo more >&2; exit 2" }

    it("sends its reason back") { expect(answers.first).to include("action" => "continue", "userMessage" => "more") }

    it "is told that it did before, and its message is no prompt" do
      expect(seen.map { it.values_at("hook_event_name", "stop_hook_active", "last_assistant_message") }).to eq([["Stop", false, "done"], ["Stop", true, "done"]])
    end
  end
end
