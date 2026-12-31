# frozen_string_literal: true

require "yaml"

# The shipped topics file says something about every block the shipped
# configuration holds, every skill the gem ships, and every agent the
# Linker points at ~/.agents/AGENTS.md.
RSpec.describe Dot::Agent::Configure::Topics do
  subject(:topics) { described_class.load(paths.topics) }

  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/work") }
  let(:example) { YAML.safe_load_file(paths.example_config) }
  let(:blocks) { Dot::Agent::Configure::Blocks.from(example:, skills: Dot::Agent::Configure::Blocks.skills_in(paths.skills_source)) }

  describe "#missing, for the shipped configuration and skills" do
    subject { topics.missing(blocks) }

    it { is_expected.to be_empty }
  end

  describe "the blocks it covers" do
    subject { blocks.map(&:id) }

    it { is_expected.to include("sources/bundled", "skills/ruby-conventions", "executables/agent-lock") }

    it("asks about every skill of the gem that is a choice") do
      expect(blocks.map(&:id).grep(%r{\Askills/})).to match_array((Dir.children(paths.skills_source) - Dot::Agent::OwnSkills::NAMES).map { "skills/#{it}" })
    end
  end

  describe "the first question" do
    it("words every flow") { expect(Dot::Agent::Configure.flows.map { topics.title(it) }).to all(match(/\A\S.*: \S/)) }
    it { expect(topics.title("curated")).to eq("Complete: everything dot-agent ships, as it is") }
    it { expect(topics.note("gemini-neon")).to include("/model") }
    it { expect(topics.note("ruby")).to be_nil }
  end

  describe "#agent_names" do
    subject { topics.agent_names }

    it { is_expected.to include("claude", "codex", "amp", "opencode", "antigravity") }
  end

  describe "#agent" do
    subject { topics.agent("opencode") }

    its(:keys) { is_expected.to eq(%w[name exists installer]) }
    it { is_expected.to include("exists" => "command -v opencode") }
    it("drops the comment that names the vendor's page") { expect(topics.agent("claude").fetch("installer")).to eq("curl -fsSL https://claude.ai/install.sh | bash") }
  end

  describe "#agent with an unknown name" do
    it { expect { topics.agent("eliza") }.to raise_error(Dot::Agent::ConfigError, /no agent named "eliza"/) }
  end

  describe "#instructions" do
    it { expect(topics.instructions("agent-lock")).to include("alock acquire") }
    it { expect(topics.instructions("nothing")).to be_nil }
  end

  describe "#missing, for a block it does not know" do
    subject { topics.missing([Dot::Agent::Configure::Block.new(kind: "skills", name: "new-skill", filtered: false)]).map(&:id) }

    it { is_expected.to eq(["skills/new-skill"]) }
  end

  describe ".load with a file that is not a mapping" do
    let(:file) { File.join(Dir.mktmpdir("topics-"), "topics.yml").tap { File.write(it, "- one\n") } }

    it { expect { described_class.load(file) }.to raise_error(Dot::Agent::ConfigError, /expected a mapping/) }
  end

  describe ".load with a file that is missing" do
    it { expect { described_class.load("/nowhere/topics.yml") }.to raise_error(Dot::Agent::ConfigError, %r{/nowhere/topics\.yml}) }
  end
end
