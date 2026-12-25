# frozen_string_literal: true

require_relative "../../../support/generated_plugin"

# What the three generated plugins have in common: a shell call, described to
# a hook as Claude Code would, and the hook's answer in each agent's own terms.
RSpec.shared_examples "a plugin that runs hooks around a shell call" do
  let(:steps) { [before_call] }
  let(:matcher) { "Bash" }

  it "gives the hook a call as Claude Code describes it, lets the call through", :aggregate_failures do
    expect(seen).to contain_exactly(include("hook_event_name" => "PreToolUse", "tool_name" => "Bash", "tool_use_id" => "1", "cwd" => home,
                                            "tool_input" => include("command" => "ls")))
    expect(answer).to eq(allowed)
  end

  describe "when the hook exits 2" do
    let(:body) { "echo not this >&2; exit 2" }

    it("blocks the call with its stderr") { expect(answer).to eq(blocked["not this"]) }
  end

  { "denies in JSON" => %({"hookSpecificOutput": {"permissionDecision": "deny", "permissionDecisionReason": "no"}}),
    "blocks in the older JSON" => %({"decision": "block", "reason": "no"}),
    "stops the agent" => %({"continue": false, "stopReason": "no"}) }.each do |label, json|
    describe "when the hook #{label}" do
      let(:body) { "echo '#{json}'" }

      it { expect(answer).to eq(blocked["no"]) }
    end
  end

  describe "when the hook asks for a person" do
    let(:body) { %(echo '{"hookSpecificOutput": {"permissionDecision": "ask", "permissionDecisionReason": "deploy"}}') }

    it { expect(answer).to eq(blocked["a hook wants a person to confirm this first: deploy"]) }
  end

  ["exit 1", "echo '{not json}'"].each do |failing|
    describe "when the hook fails with #{failing}" do
      let(:body) { failing }

      it("lets the call through") { expect(answer).to eq(allowed) }
    end
  end

  describe "when a hook whose failure blocks fails" do
    let(:handler) { super().merge("onFailure" => "block") }
    let(:body) { "echo oops >&2; exit 1" }

    it { expect(answer.values.last).to match(/a hook exited 1, and its onFailure is "block".*oops/m) }
  end

  describe "when a hook whose failure blocks takes too long" do
    let(:handler) { super().merge("timeout" => 1, "onFailure" => "block") }
    let(:body) { "sleep 30" }

    it { expect(answer.values.last).to include("a hook timed out after 1s") }
  end

  # The program left behind holds the hook's output open for longer than the hook may take.
  describe "when the hook exits 2 and leaves a program running" do
    let(:handler) { super().merge("timeout" => 20) }
    let(:body) { "sleep 25 &\necho not this >&2; exit 2" }

    it("blocks, and does not wait for it") { expect(answer).to eq(blocked["not this"]) }
    it("takes little longer than the hook") { expect(seconds { run }).to be < 10 }
  end

  denial = %(echo '{"hookSpecificOutput": {"permissionDecision": "deny", "permissionDecisionReason": "no"}}')
  { "then hangs until its timeout" => "#{denial}; sleep 30", "then is killed" => "#{denial}; kill -9 $$", "then crashes" => "#{denial}; exit 1",
    "among other output" => "echo checking; #{denial}; echo done" }.each do |label, denying|
    describe "when the hook says no #{label}" do
      let(:handler) { super().merge("timeout" => 1) }
      let(:body) { denying }

      it("still blocks") { expect(answer).to eq(blocked["no"]) }
    end
  end

  # Past both validators, which refuse it: Node turns a longer delay into a millisecond.
  describe "when a timeout is longer than a timer can be" do
    let(:body) { "sleep 1; echo no >&2; exit 2" }

    before { File.write(files[agent], File.read(files[agent]).sub(/("command": "[^\n]*hook\.sh")/, '\1, "timeout": 2200000')) }

    it("waits for the hook") { expect(answer).to eq(blocked["no"]) }
  end

  describe "when the hook rewrites the call to nonsense" do
    let(:body) { %(echo '{"hookSpecificOutput": {"updatedInput": "ls"}}') }

    it { expect(answer).to eq(blocked["a hook rewrote this call's input to something that is no input"]) }
  end

  describe "when the hook runs in the background" do
    let(:handler) { super().merge("async" => true) }
    let(:body) { "exit 2" }

    it("cannot block") { expect(answer).to eq(allowed) }
  end

  describe "when the hook rewrites the call" do
    let(:body) { %(echo '{"hookSpecificOutput": {"updatedInput": {"command": "ls -a"}}}') }

    it("uses the agent's own field names") { expect(answer&.fetch("input") || run["answers"].last["event"]["input"]).to eq(rewritten) }
  end

  # Ruby and JavaScript disagree on this one, so both validators take it.
  { "(?<n>a)(?<n>b)" => 1, "Edit|Write" => 0, "Edit, Bash" => 1, "^Ba" => 1, "*" => 1, "" => 1, "Bas" => 0 }.each do |pattern, times|
    describe "with the matcher #{pattern.inspect}" do
      let(:matcher) { pattern }

      it { expect(seen.size).to eq(times) }
    end
  end

  describe "when a PreToolUse hook adds context" do
    let(:steps) { [before_call, after_call] }
    let(:body) { %(echo '{"hookSpecificOutput": {"additionalContext": "a note"}}') }

    it("comes with the result") { expect(JSON.generate(run["answers"].last)).to match(/out.*a note/) }
  end

  describe "after the call" do
    let(:event) { "PostToolUse" }
    let(:steps) { [after_call] }
    let(:body) { "echo look again >&2; exit 2" }

    it("adds what the hook said to the result") { expect(JSON.generate(run["answers"].last)).to match(/out.*look again/) }
    it("tells the hook the result") { expect(seen).to contain_exactly(include("tool_response")) }
  end
end

RSpec.describe "the plugins `dota hooks --typescript` generates" do # rubocop:disable RSpec/DescribeClass
  include_context "with a generated plugin"

  describe "for Pi" do
    let(:agent) { "pi" }
    let(:call) { { "toolCallId" => "1", "toolName" => "bash", "input" => { "command" => "ls" } } }
    let(:before_call) { ["tool_call", call] }
    let(:after_call) { ["tool_result", call.merge("content" => [{ "type" => "text", "text" => "out" }])] }
    let(:allowed) { nil }
    let(:blocked) { ->(text) { { "block" => true, "reason" => text } } }
    let(:rewritten) { { "command" => "ls -a" } }

    it_behaves_like "a plugin that runs hooks around a shell call"
  end

  describe "for Amp" do
    let(:agent) { "amp" }
    let(:call) { { "toolUseID" => "1", "tool" => "shell_command", "input" => { "cmd" => "ls" } } }
    let(:before_call) { ["tool.call", call] }
    let(:after_call) { ["tool.result", call.merge("status" => "done", "output" => "out")] }
    let(:allowed) { { "action" => "allow" } }
    let(:blocked) { ->(text) { { "action" => "reject-and-continue", "message" => text } } }
    let(:rewritten) { { "cmd" => "ls -a" } }

    it_behaves_like "a plugin that runs hooks around a shell call"
  end

  describe "for opencode" do
    let(:agent) { "opencode" }
    let(:call) { { "id" => "1", "tool" => "shell", "input" => { "command" => "ls" } } }
    let(:before_call) { ["execute.before", call] }
    let(:after_call) { ["execute.after", call.merge("status" => "completed", "result" => { "content" => "out" })] }
    let(:allowed) { nil }
    let(:blocked) { ->(text) { { "thrown" => text } } }
    let(:rewritten) { { "command" => "ls -a" } }

    it_behaves_like "a plugin that runs hooks around a shell call"
  end
end
