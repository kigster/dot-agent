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
      "configurations" => Dot::Agent::Configure.flows.to_h { [it, { "title" => it.upcase, "purpose" => "for #{it}" }] },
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

  describe "#flow, at a terminal with nothing given" do
    subject(:picked) { described_class.new(blocks:, topics:, prompt:).flow(saved:) }

    let(:prompt) { instance_double(TTY::Prompt, select: "python") }
    let(:menu) { Dot::Agent::Configure.flows.to_h { ["#{it.upcase}: for #{it}", it] } }

    before { picked }

    it { is_expected.to eq("python") }

    it "offers every configuration on one screen" do
      expect(prompt).to have_received(:select).with("Which configuration do you want to start from?", menu, default: 1, per_page: menu.size)
    end

    describe "when the last run saved one" do
      let(:saved) { parsed("flow" => "codex") }

      it { expect(prompt).to have_received(:select).with(anything, menu, default: 5, per_page: menu.size) }
    end
  end

  describe "#agents, at a terminal" do
    subject(:picked) { described_class.new(blocks:, topics:, prompt:).agents(saved:) }

    let(:prompt) { instance_double(TTY::Prompt, multi_select: %w[codex]) }

    it { is_expected.to eq(%w[codex]) }
  end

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

  describe "the manual flow under -y" do
    let(:flow) { "manual" }
    let(:yes) { true }
    let(:saved) { parsed("sources" => { "remote" => "unfilter" }, "skills" => { "beta" => "drop" }, "agents" => ["codex"]) }

    its(:choices) { is_expected.to eq(every_keep.merge("sources/remote" => "unfilter", "skills/beta" => "drop")) }
    its(:agents) { is_expected.to eq(["codex"]) }
  end

  describe "an answer that differs from the flow" do
    let(:flow) { "minimal" }
    let(:given) { parsed("executables" => { "lint" => true }) }

    its(:flow) { is_expected.to eq("minimal") }
    its(:choices) { is_expected.to include("executables/lint" => "keep", "sources/remote" => "drop") }
  end

  describe "the manual flow with every answer in the file and nobody at a terminal" do
    let(:flow) { "manual" }
    let(:given) do
      parsed("sources" => { "bundled" => "drop", "remote" => "keep" }, "executables" => { "lint" => "drop" }, "agents" => ["claude"])
    end

    its(:choices) { is_expected.to eq("sources/bundled" => "drop", "sources/remote" => "keep", "executables/lint" => "drop") }
    its(:agents) { is_expected.to eq(["claude"]) }
  end

  describe "the manual flow with a question left and nobody at a terminal" do
    let(:flow) { "manual" }

    it { expect { answers }.to raise_error(Dot::Agent::UsageError, /nobody at a terminal.*-y/) }
  end

  describe "the manual flow at a terminal" do
    let(:flow) { "manual" }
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

  describe "the manual flow at a terminal with saved answers" do
    let(:flow) { "manual" }
    let(:saved) { parsed("sources" => { "remote" => "drop" }, "agents" => ["codex"]) }
    let(:prompt) { instance_double(TTY::Prompt, select: "keep", multi_select: %w[codex]) }

    before { answers }

    it { expect(prompt).to have_received(:select).with("remote (source): someone else's", anything, default: 3) }
    it { expect(prompt).to have_received(:multi_select).with("Which coding agents do you use?", anything, default: [2]) }
  end

  describe "dropping the bundled source at a terminal" do
    let(:flow) { "manual" }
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
    let(:flow) { "manual" }
    let(:prompt) { instance_double(TTY::Prompt).tap { allow(it).to receive(:select).and_raise(TTY::Reader::InputInterrupt) } }

    it { expect { answers }.to raise_error(Interrupt) }
  end

  describe "when the terminal closes" do
    let(:flow) { "custom" }
    let(:prompt) do
      TTY::Prompt.new(input: Dot::Agent::PromptInput.new(File.open(File::NULL)), output: StringIO.new, interrupt: :signal)
    end

    it { expect { answers }.to raise_error(Dot::Agent::UsageError, /the terminal closed before every question was answered.*--answers FILE/) }
  end
end
