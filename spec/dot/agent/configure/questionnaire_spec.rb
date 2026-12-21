# frozen_string_literal: true

require "tty-prompt"

RSpec.describe Dot::Agent::Configure::Questionnaire do
  subject(:answers) { described_class.new(blocks:, topics:, prompt:).call(flow:, given:, saved:, yes:) }

  let(:example) do
    { "sources" => [{ "name" => "bundled", "bundled" => true }, { "name" => "remote", "include_skills" => "/a/" }],
      "executables" => [{ "name" => "lint" }] }
  end
  let(:blocks) { Dot::Agent::Configure::Blocks.from(example:, skills: %w[alpha beta]) }
  let(:topics) do
    Dot::Agent::Configure::Topics.new(
      "sources" => { "bundled" => "the gem's skills", "remote" => "someone else's" },
      "skills" => { "alpha" => "first", "beta" => "second" },
      "executables" => { "lint" => { "purpose" => "checks" } },
      "agents" => { "claude" => { "purpose" => "Claude Code", "exists" => "true", "installer" => "true" },
                    "codex" => { "purpose" => "Codex", "exists" => "true", "installer" => "true" } }
    )
  end
  let(:prompt) { nil }
  let(:flow) { nil }
  let(:yes) { false }
  let(:given) { Dot::Agent::Configure::Answers.none }
  let(:saved) { Dot::Agent::Configure::Answers.none }
  let(:every_keep) do
    { "sources/bundled" => "keep", "skills/alpha" => "keep", "skills/beta" => "keep", "sources/remote" => "keep", "executables/lint" => "keep" }
  end

  # @param document [Hash]
  # @return [Dot::Agent::Configure::Answers]
  def parsed(document) = Dot::Agent::Configure::Answers.parse(document, blocks:, agents: %w[claude codex])

  describe "the curated flow" do
    let(:flow) { "curated" }

    its(:choices) { is_expected.to eq(every_keep) }
    its(:agents) { is_expected.to eq([]) }
    its(:flow) { is_expected.to eq("curated") }
  end

  describe "the minimal flow" do
    let(:flow) { "minimal" }

    its(:choices) { is_expected.to eq("sources/bundled" => "drop", "sources/remote" => "drop", "executables/lint" => "drop") }
    its(:agents) { is_expected.to eq([]) }
  end

  describe "-y without a flow" do
    let(:yes) { true }

    its(:flow) { is_expected.to eq("curated") }
    its(:choices) { is_expected.to eq(every_keep) }
  end

  describe "the custom flow under -y" do
    let(:flow) { "custom" }
    let(:yes) { true }
    let(:saved) { parsed("sources" => { "remote" => "unfilter" }, "skills" => { "beta" => "drop" }, "agents" => ["codex"]) }

    its(:choices) { is_expected.to eq(every_keep.merge("sources/remote" => "unfilter", "skills/beta" => "drop")) }
    its(:agents) { is_expected.to eq(["codex"]) }
  end

  describe "the flow named in the answers" do
    let(:given) { parsed("flow" => "minimal", "executables" => { "lint" => true }) }

    its(:flow) { is_expected.to eq("minimal") }
    its(:choices) { is_expected.to include("executables/lint" => "keep", "sources/remote" => "drop") }
  end

  describe "the custom flow with every answer in the file and nobody at a terminal" do
    let(:flow) { "custom" }
    let(:given) do
      parsed("sources" => { "bundled" => "drop", "remote" => "keep" }, "executables" => { "lint" => "drop" }, "agents" => ["claude"])
    end

    its(:choices) { is_expected.to eq("sources/bundled" => "drop", "sources/remote" => "keep", "executables/lint" => "drop") }
    its(:agents) { is_expected.to eq(["claude"]) }
  end

  describe "the custom flow with a question left and nobody at a terminal" do
    let(:flow) { "custom" }

    it { expect { answers }.to raise_error(Dot::Agent::UsageError, /nobody at a terminal.*-y/) }
  end

  describe "the custom flow at a terminal" do
    let(:flow) { "custom" }
    let(:prompt) { instance_double(TTY::Prompt, select: "keep", multi_select: %w[claude]) }

    before { answers }

    its(:agents) { is_expected.to eq(%w[claude]) }

    it { expect(prompt).to have_received(:select).exactly(5).times }

    it "says what a filtered source is for, and offers to remove its filters" do
      expect(prompt).to have_received(:select).with(
        "remote (source): someone else's",
        { "keep it as it is" => "keep", "remove its filters and install everything it offers" => "unfilter", "drop it" => "drop" },
        default: 1
      )
    end

    it { expect(prompt).to have_received(:select).with("alpha (skill): first", { "keep it as it is" => "keep", "drop it" => "drop" }, default: 1) }
    it { expect(prompt).to have_received(:multi_select).with("Which coding agents do you use?", { "claude: Claude Code" => "claude", "codex: Codex" => "codex" }) }
  end

  describe "the custom flow at a terminal with saved answers" do
    let(:flow) { "custom" }
    let(:saved) { parsed("sources" => { "remote" => "drop" }, "agents" => ["codex"]) }
    let(:prompt) { instance_double(TTY::Prompt, select: "keep", multi_select: %w[codex]) }

    before { answers }

    it { expect(prompt).to have_received(:select).with("remote (source): someone else's", anything, default: 3) }
    it { expect(prompt).to have_received(:multi_select).with("Which coding agents do you use?", anything, default: [2]) }
  end

  describe "dropping the bundled source at a terminal" do
    let(:flow) { "custom" }
    let(:prompt) do
      instance_double(TTY::Prompt, multi_select: []).tap do |asked|
        allow(asked).to receive(:select) { |question, *| question.start_with?("bundled") ? "drop" : "keep" }
      end
    end

    before { answers }

    it("asks nothing about its skills") { expect(prompt).to have_received(:select).exactly(3).times }
    its(:choices) { is_expected.not_to include("skills/alpha") }
  end

  describe "when the person cancels" do
    let(:flow) { "custom" }
    let(:prompt) { instance_double(TTY::Prompt).tap { allow(it).to receive(:select).and_raise(TTY::Reader::InputInterrupt) } }

    it { expect { answers }.to raise_error(Interrupt) }
  end
end
