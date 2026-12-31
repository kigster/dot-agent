# frozen_string_literal: true

require "stringio"
require "tmpdir"
require "tty-prompt"
require "yaml"
require_relative "../../support/editor_scripts"

# `configure` with a person at the terminal, through the facade: the
# questions, then "add more sections?" and the editor it opens.
RSpec.describe Dot::Agent::Configure, ".write" do
  include EditorScripts

  # @return [String]
  def agents_question = "Which coding agents do you use?"

  # @return [String]
  def flows_question = "Which configurations do you want to start from? Several are combined."

  subject(:write) do
    described_class.write(paths:, reporter: Dot::Agent::Reporter.new(err: stderr, color: false), prompt:, flow:, answers:, yes:, with:, env:, context:)
  end

  let(:root) { Dir.mktmpdir("configure-walk-") }
  let(:scripts_dir) { File.join(root, "editors") }
  let(:paths) { Dot::Agent::Paths.default(env: { "XDG_CONFIG_HOME" => File.join(root, "xdg") }, home: root) }
  let(:env) { { "PATH" => scripts_dir, "VISUAL" => "", "EDITOR" => "" } }
  let(:stderr) { StringIO.new }
  let(:flow) { "manual" }
  let(:answers) { nil }
  let(:context) { false }
  let(:yes) { false }
  let(:with) { "vim" }
  let(:more) { false }
  let(:agents) { %w[claude] }
  let(:picked) { %w[manual] }
  let(:questions) { [] }
  let(:prompt) do
    instance_double(TTY::Prompt, yes?: more).tap do |terminal|
      allow(terminal).to receive(:multi_select) do |question, menu, **|
        questions << question
        { agents_question => agents, flows_question => picked, Dot::Agent::Configure::Questionnaire::QUESTIONS.fetch("unfiltered") => [] }.fetch(question) { menu.values }
      end
    end
  end
  let(:configuration) { YAML.safe_load_file(paths.config_file) }

  before do
    FileUtils.mkdir_p(File.dirname(paths.config_file))
    install_editor("vim")
  end

  after { FileUtils.remove_entry(root) }

  describe "answering every question" do
    before { write }

    it { expect(prompt).to have_received(:multi_select).with("Which sources do you want?", satisfy { |menu| menu.keys.grep(/\Agoogle-cloud-data: Google Cloud data skills/).any? }, any_args) }
    it { expect(prompt).to have_received(:multi_select).with("Which coding agents do you use?", hash_including("amp: Amp, Sourcegraph's coding agent" => "amp"), any_args) }
    it { expect(prompt).to have_received(:yes?).with("Add more sections in your editor?", default: false) }
    it { expect(configuration.fetch("agents").map { it.fetch("name") }).to eq(%w[claude]) }
    it("keeps the filters nobody took off") { expect(configuration.fetch("sources").find { it["name"] == "google-cloud-data" }).to include("include_skills") }
    it("opens no editor on a no") { expect(arguments_of("vim")).to be_nil }
  end

  describe "asking for more sections" do
    let(:more) { true }

    before { write }

    it { expect(arguments_of("vim")).to eq([paths.config_file]) }
    it { expect(stderr.string).to include("#{paths.config_file} is valid") }
  end

  describe "with no flow" do
    let(:flow) { nil }
    let(:picked) { %w[ruby] }
    let(:agents) { %w[codex] }

    before { write }

    describe "picking a starting configuration that names no agent" do
      it("asks for the configuration and the agents, nothing about its blocks") { expect(questions).to eq([flows_question, agents_question]) }
      it { expect(configuration.fetch("sources").map { it.fetch("name") }).to include("ruby-marketplace") }
      it { expect(configuration.fetch("agents").map { it.fetch("name") }).to eq(%w[codex]) }
    end

    describe "picking one that names its agent" do
      let(:picked) { %w[claude-code] }

      it { expect(questions).to eq([flows_question]) }
      it { expect(configuration.fetch("agents").map { it.fetch("name") }).to eq(%w[claude]) }
    end

    describe "picking several" do
      let(:picked) { %w[ruby python claude-code] }

      it "merges them, asks for no agent when one names its own, and offers the same next time", :aggregate_failures do
        expect(questions).to eq([flows_question])
        expect(configuration.fetch("sources").map { it.fetch("name") })
          .to eq(%w[bundled ruby-marketplace astral pydantic anthropic private-skills])
        expect(configuration.fetch("executables").map { it.fetch("name") }).to eq(%w[uv agent-lock])
        expect(YAML.safe_load_file(paths.customizations)).to eq("flow" => picked, "agents" => %w[claude])
      end
    end

    describe "with an answers file that names none either" do
      let(:answers) { File.join(root, "answers.yml").tap { File.write(it, "sources:\n  bundled: drop\n") } }

      it("asks about the blocks the file leaves out, not which configuration") { expect(questions.first).to eq("Which sources do you want?") }
    end

    describe "picking the complete one" do
      let(:picked) { %w[curated] }

      it("asks nothing about its blocks") { expect(questions).to eq([flows_question, agents_question]) }
      it { expect(configuration.fetch("agents").map { it.fetch("name") }).to eq(%w[codex]) }
    end

    describe "picking the manual selection" do
      let(:picked) { %w[manual] }

      it { expect(questions).to include("Which sources do you want?") }
    end
  end

  describe "-y at a terminal" do
    let(:yes) { true }
    let(:flow) { nil }

    before { write }

    it "asks nothing, opens the editor without asking", :aggregate_failures do
      expect(questions).to be_empty
      expect(arguments_of("vim")).to eq([paths.config_file])
      expect(prompt).not_to have_received(:yes?)
    end
  end

  describe "the context files, after the configuration" do
    let(:context) { true }

    before { write }

    it("are the last thing the editor opens") { expect(arguments_of("vim")).to eq([File.join(paths.profile, "context", "how-i-like-to-work.md")]) }
    it { expect(File).to exist(paths.config_file) }
  end

  describe "the context files with no editor to open" do
    let(:context) { true }
    let(:with) { nil }

    before { write }

    it { expect(stderr.string).to include("set $VISUAL or $EDITOR", "your configuration is written") }
    it { expect(Dir.glob(File.join(paths.profile, "context", "*"))).to be_empty }
  end

  describe "-y at a terminal with no editor to open" do
    let(:yes) { true }
    let(:with) { nil }

    before { write }

    it { expect(stderr.string).to include("set $VISUAL or $EDITOR", "the configuration is written, so open #{paths.config_file} yourself") }
    it { expect(File).to exist(paths.config_file) }
  end

  describe "cancelling at the last question" do
    before { allow(prompt).to receive(:yes?).and_raise(TTY::Reader::InputInterrupt) }

    it { expect { write }.to raise_error(Interrupt) }
  end

  describe "when the input ends at the last question" do
    before do
      allow(prompt).to receive(:yes?).and_raise(EOFError)
      write
    end

    it { expect(stderr.string).to include("the input ended; the configuration is written") }
    it { expect(File).to exist(paths.config_file) }
  end
end
