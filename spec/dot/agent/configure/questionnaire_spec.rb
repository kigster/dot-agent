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

  describe "#flows, at a terminal with nothing given" do
    subject(:picked) { described_class.new(blocks:, topics:, prompt:).flows(saved:) }

    let(:prompt) { instance_double(TTY::Prompt, warn: nil).tap { allow(it).to receive(:multi_select).and_return(*replies) } }
    let(:replies) { [%w[ruby python]] }
    let(:menu) { Dot::Agent::Configure.flows.to_h { ["#{it.upcase}: for #{it}", it] } }
    let(:question) { "Which configurations do you want to start from? Several are combined." }

    before { picked }

    it { is_expected.to eq(%w[ruby python]) }
    it("offers every one on one screen, none marked") { expect(prompt).to have_received(:multi_select).with(question, menu, per_page: menu.size, min: 1) }

    describe "when the last run saved some" do
      let(:saved) { parsed("flow" => %w[codex ruby]) }

      it { expect(prompt).to have_received(:multi_select).with(question, menu, per_page: menu.size, min: 1, default: [1, menu.values.index("codex") + 1]) }
    end

    describe "when the picked ones do not go together" do
      let(:replies) { [%w[ruby manual], %w[manual]] }

      it { is_expected.to eq(%w[manual]) }
      it("says why, and asks again") { expect(prompt).to have_received(:warn).with(/manual is a whole configuration, so it goes with no other/).once }

      it "keeps what was picked marked" do
        marked = [1, menu.values.index("manual") + 1]
        expect(prompt).to have_received(:multi_select).with(question, menu, per_page: menu.size, min: 1, default: marked)
      end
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
    its(:flows) { is_expected.to eq(%w[curated]) }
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

    its(:flows) { is_expected.to eq(%w[minimal]) }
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
    let(:replies) { {} }
    let(:questions) { [] }
    let(:prompt) do
      instance_double(TTY::Prompt).tap do |terminal|
        allow(terminal).to receive(:multi_select) do |question, menu, **options|
          questions << [question, menu.keys, options[:default]]
          reply = replies.find { |words, _| question.include?(words) }&.last
          if reply
            menu.values.select { |value| reply.include?(value.respond_to?(:name) ? value.name : value) }
          else
            menu.values
          end
        end
      end
    end

    before { answers }

    it "asks one list for each kind, with everything marked but the filters and the agents" do
      expect(questions).to eq([
                                ["Which sources do you want?", ["bundled: the gem's skills", "remote: someone else's"], [1, 2]],
                                ["Which of these should install everything they offer, without the filters dot-agent ships?", ["remote: someone else's"], nil],
                                ["Which of dot-agent's own skills do you want?", ["alpha: first", "beta: second"], [1, 2]],
                                ["Which command-line tools do you want?", ["lint: checks"], [1]],
                                ["Which coding agents do you use?", ["claude: Claude Code", "codex: Codex"], nil]
                              ])
    end

    describe "when some are picked" do
      let(:replies) { { "sources" => %w[bundled remote], "without the filters" => [], "own skills" => %w[beta], "tools" => [], "agents do" => %w[claude] } }

      its(:choices) { is_expected.to eq(every_keep.merge("skills/alpha" => "drop", "executables/lint" => "drop")) }
      its(:agents) { is_expected.to eq(%w[claude]) }
    end

    describe "when a filtered source is picked again to install all it offers" do
      its(:choices) { is_expected.to include("sources/remote" => "unfilter", "sources/bundled" => "keep") }
    end

    describe "when the bundled source is left out" do
      let(:replies) { { "sources" => [] } }

      it("asks nothing about its skills, or about filters") { expect(questions.map(&:first)).to eq(described_class::QUESTIONS.values_at("sources", "executables", "agents")) }
      its(:choices) { is_expected.not_to include("skills/alpha") }
    end

    describe "with saved answers" do
      let(:saved) { parsed("sources" => { "remote" => "unfilter" }, "skills" => { "alpha" => "drop" }, "agents" => ["codex"]) }

      it("marks what they kept") { expect(questions.map(&:last)).to eq([[1, 2], [1], [2], [1], [2]]) }
    end

    describe "with a saved flow that is no more" do
      subject(:flows) { Dot::Agent::Configure::Answers.parse({ "flow" => %w[ruby cobol] }, blocks:, agents: [], strict: false).flows }

      it("keeps the others") { expect(flows).to eq(%w[ruby]) }
    end

    describe "with some answers in the file" do
      let(:given) { parsed("sources" => { "remote" => "keep" }, "executables" => { "lint" => "drop" }) }

      it("offers only what the file leaves out") { expect(questions.map { it[1] }.flatten.grep(/remote|lint/)).to be_empty }
      its(:choices) { is_expected.to include("sources/remote" => "keep", "executables/lint" => "drop") }
    end
  end

  describe "when the person cancels" do
    let(:flow) { "manual" }
    let(:prompt) { instance_double(TTY::Prompt).tap { allow(it).to receive(:multi_select).and_raise(TTY::Reader::InputInterrupt) } }

    it { expect { answers }.to raise_error(Interrupt) }
  end

  describe "when the input ends" do
    let(:flow) { "manual" }
    let(:prompt) { Dot::Agent::TerminalPrompt.new(input: File.open(File::NULL), output: StringIO.new) }

    it { expect { answers }.to raise_error(Dot::Agent::UsageError, /the input ended before every question was answered.*--answers FILE/) }
  end
end
