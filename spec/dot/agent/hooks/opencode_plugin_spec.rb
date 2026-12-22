# frozen_string_literal: true

require_relative "../../../support/generated_plugin"

RSpec.describe "the plugin for opencode" do # rubocop:disable RSpec/DescribeClass
  include_context "with a generated plugin"

  let(:agent) { "opencode" }

  describe "patches" do
    let(:matcher) { "Write" }
    let(:patch) { "*** Begin Patch\n*** Update File: a.rb\n*** Add File: b.rb\n*** End Patch" }
    let(:steps) { [["execute.before", { "id" => "1", "tool" => "patch", "input" => { "patchText" => patch } }]] }

    it "are one call per file" do
      expect(seen.map { it["tool_input"]["file_path"] }).to eq([File.join(home, "b.rb")])
    end

    describe "in a form dota cannot read" do
      let(:patch) { "diff --git a/a.rb b/a.rb" }

      it("still reach the hook") { expect(seen.size).to eq(1) }
    end

    describe "when a hook rewrites one" do
      let(:body) { %(echo '{"hookSpecificOutput": {"updatedInput": {"file_path": "c.rb"}}}') }

      it("are blocked, since dota cannot apply it") { expect(answer["thrown"]).to include("dota cannot apply") }
    end
  end

  describe "failed calls" do
    let(:event) { "PostToolUseFailure" }
    let(:steps) { [["execute.after", { "id" => "1", "tool" => "read", "input" => { "path" => "a" }, "status" => "error", "error" => { "message" => "gone" } }]] }

    it { expect(seen).to contain_exactly(include("error" => "gone", "tool_name" => "Read", "tool_input" => include("file_path" => File.join(home, "a")))) }
  end

  it("tells opencode 1 that no hook runs") { expect(File.read(files["opencode"])).to include("this plugin needs OpenCode 2") }
end
