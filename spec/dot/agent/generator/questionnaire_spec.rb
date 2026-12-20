# frozen_string_literal: true

require "tty-prompt"

RSpec.describe Dot::Agent::Generator::Questionnaire do
  subject(:questionnaire) { described_class.new(example:, prompt:) }

  let(:example) do
    { "agents" => [],
      "executables" => [{ "name" => "lint", "installer" => "true" }],
      "sources" => [{ "name" => "bundled", "type" => "skills", "bundled" => true },
                    { "name" => "remote", "type" => "skills", "repo" => "https://example.com/r" },
                    { "name" => "mine", "type" => "skills", "local" => "src/skills" }] }
  end
  let(:prompt) { nil }
  let(:flow) { "curated" }
  let(:answers) { {} }
  let(:yes) { false }
  let(:configuration) { questionnaire.call(flow:, answers:, yes:) }

  # @return [Array<String>] the names of the sources the configuration kept
  def kept = configuration.fetch("sources").map { it.fetch("name") }

  its(:questions) { is_expected.to eq(%w[bundled remote mine executables]) }

  describe "an example with nothing to ask about" do
    let(:example) { { "agents" => [], "executables" => [], "sources" => [] } }

    it { expect(configuration.fetch("sources")).to eq([]) }
  end

  describe "the curated flow" do
    it { expect(kept).to eq(%w[bundled remote mine]) }
    it { expect(configuration.fetch("executables")).to eq(example.fetch("executables")) }
    it { expect(configuration.fetch("agents")).to eq([]) }

    describe "with answers that decline a source" do
      let(:answers) { { "remote" => false, "executables" => false } }

      it { expect(kept).to eq(%w[bundled mine]) }
      it { expect(configuration.fetch("executables")).to eq([]) }
    end
  end

  describe "the minimal flow" do
    let(:flow) { "minimal" }

    it { expect(kept).to eq([]) }
    it { expect(configuration.fetch("executables")).to eq([]) }

    describe "with an answer that accepts one" do
      let(:answers) { { "mine" => true } }

      it { expect(kept).to eq(%w[mine]) }
    end
  end

  describe "the custom flow" do
    let(:flow) { "custom" }

    describe "with nobody at a terminal" do
      it { expect { configuration }.to raise_error(Dot::Agent::UsageError, /nobody at a terminal/) }
    end

    describe "with nobody at a terminal and every answer in the file" do
      let(:answers) { { "bundled" => true, "remote" => false, "mine" => false, "executables" => true } }

      it { expect(kept).to eq(%w[bundled]) }
    end

    describe "with --yes" do
      let(:yes) { true }

      it { expect(kept).to eq(%w[bundled remote mine]) }
    end

    describe "at a terminal" do
      let(:prompt) { instance_double(TTY::Prompt) }

      before do
        allow(prompt).to receive(:yes?) { |question, **| !question.start_with?("Install remote") }
      end

      it { expect(kept).to eq(%w[bundled mine]) }

      {
        "Install bundled, the skills that ship with dot-agent?" => "the bundled source",
        "Install remote, https://example.com/r?" => "a repository source",
        "Install mine, whatever you add to the profile's src/skills?" => "a profile-local source",
        "Install lint?" => "the executables"
      }.each do |question, what|
        it "asks about #{what}" do
          configuration
          expect(prompt).to have_received(:yes?).with(question, default: true)
        end
      end
    end

    describe "when the person cancels" do
      let(:prompt) { instance_double(TTY::Prompt) }

      before { allow(prompt).to receive(:yes?).and_raise(TTY::Reader::InputInterrupt) }

      it { expect { configuration }.to raise_error(Interrupt) }
    end
  end

  describe "no flow" do
    let(:flow) { nil }

    describe "with --yes" do
      let(:yes) { true }

      it { expect(kept).to eq(%w[bundled remote mine]) }
    end

    describe "with one in the answers file" do
      let(:answers) { { "flow" => "minimal" } }

      it { expect(kept).to eq([]) }
    end

    describe "at a terminal" do
      let(:prompt) { instance_double(TTY::Prompt, select: "minimal") }

      it { expect(kept).to eq([]) }
    end

    describe "with nobody at a terminal" do
      it { expect { configuration }.to raise_error(Dot::Agent::UsageError, /--flow curated or minimal/) }
    end
  end

  describe "an unknown flow" do
    let(:flow) { "everything" }

    it { expect { configuration }.to raise_error(Dot::Agent::ConfigError, /flow: "everything" is not one of curated, custom, minimal/) }
  end

  describe "an answer to a question nobody asks" do
    let(:answers) { { "elsewhere" => true } }

    it { expect { configuration }.to raise_error(Dot::Agent::ConfigError, /answers: elsewhere: expected flow or one of/) }
  end

  describe "an answer that is not true or false" do
    let(:answers) { { "remote" => "yes" } }

    it { expect { configuration }.to raise_error(Dot::Agent::ConfigError, /remote must be true or false/) }
  end

  describe "an example with no executables" do
    let(:example) { super().merge("executables" => []) }

    its(:questions) { is_expected.to eq(%w[bundled remote mine]) }
    it { expect(configuration.fetch("executables")).to eq([]) }
  end

  describe "the example the gem ships" do
    let(:example) { YAML.safe_load_file(Dot::Agent::Paths.default.example_config) }

    its(:questions) { is_expected.to eq(%w[bundled google-cloud-data private-skills private-plugins executables]) }
    it("passes both validators as curated") { expect(Dot::Agent::Sources.validate(configuration)).to be_truthy }
  end
end
