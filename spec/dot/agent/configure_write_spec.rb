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

  subject(:write) do
    described_class.write(paths:, reporter: Dot::Agent::Reporter.new(err: stderr, color: false), prompt:, yes:, with:, env:)
  end

  let(:root) { Dir.mktmpdir("configure-walk-") }
  let(:scripts_dir) { File.join(root, "editors") }
  let(:paths) { Dot::Agent::Paths.default(env: { "XDG_CONFIG_HOME" => File.join(root, "xdg") }, home: root) }
  let(:env) { { "PATH" => scripts_dir, "VISUAL" => "", "EDITOR" => "" } }
  let(:stderr) { StringIO.new }
  let(:yes) { false }
  let(:with) { "vim" }
  let(:more) { false }
  let(:prompt) { instance_double(TTY::Prompt, select: "keep", multi_select: %w[claude], yes?: more) }
  let(:configuration) { YAML.safe_load_file(paths.config_file) }

  before do
    FileUtils.mkdir_p(File.dirname(paths.config_file))
    install_editor("vim")
  end

  after { FileUtils.remove_entry(root) }

  describe "answering every question" do
    before { write }

    it { expect(prompt).to have_received(:select).with(/\Agoogle-cloud-data \(source\): Google Cloud data skills/, anything, default: 1) }
    it { expect(prompt).to have_received(:multi_select).with("Which coding agents do you use?", hash_including("amp: Amp, Sourcegraph's coding agent" => "amp")) }
    it { expect(prompt).to have_received(:yes?).with("Add more sections in your editor?", default: false) }
    it { expect(configuration.fetch("agents").map { it.fetch("name") }).to eq(%w[claude]) }
    it("opens no editor on a no") { expect(arguments_of("vim")).to be_nil }
  end

  describe "asking for more sections" do
    let(:more) { true }

    before { write }

    it { expect(arguments_of("vim")).to eq([paths.config_file]) }
    it { expect(stderr.string).to include("#{paths.config_file} is valid") }
  end

  describe "-y at a terminal" do
    let(:yes) { true }

    before { write }

    it("asks nothing") { expect(prompt).not_to have_received(:select) }
    it("opens the editor without asking") { expect(arguments_of("vim")).to eq([paths.config_file]) }
    it { expect(prompt).not_to have_received(:yes?) }
  end

  describe "-y at a terminal with no editor to open" do
    let(:yes) { true }
    let(:with) { nil }

    before { write }

    it { expect(stderr.string).to include("set $VISUAL or $EDITOR", "the configuration is written, so open #{paths.config_file} yourself") }
    it { expect(File).to exist(paths.config_file) }
  end

  describe "cancelling at the last question" do
    let(:prompt) do
      instance_double(TTY::Prompt, select: "keep", multi_select: []).tap { allow(it).to receive(:yes?).and_raise(TTY::Reader::InputInterrupt) }
    end

    it { expect { write }.to raise_error(Interrupt) }
  end
end
