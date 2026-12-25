# frozen_string_literal: true

require "tmpdir"
require_relative "../../support/fake_terminal"
require_relative "../../support/recording_runner"

RSpec.describe Dot::Agent::Concept do
  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/home/alan") }
  let(:out) { FakeTerminal.new }
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:env) { {} }
  let(:columns) { 120 }

  describe ".explain" do
    subject(:explain) do
      described_class.explain(paths:, out:, reporter:, formats:, env:, columns:, programs:, scratch:)
    end

    let(:formats) { [] }
    let(:runner) { RecordingRunner.new }
    let(:programs) { described_class::Programs.new(runner:, host_os: "darwin25") }
    let(:scratch) { Dir.mktmpdir("concept-") }
    let(:plain_lines) { out.string.gsub(/\e\[[\d;]*m/, "").lines(chomp: true) }

    after { FileUtils.remove_entry(scratch) }

    [[], [:text]].each do |chosen|
      describe "with formats #{chosen}" do
        let(:formats) { chosen }

        before { explain }

        it("colours a terminal") { expect(out.string).to include("\e[") }
        it { expect(plain_lines.map(&:length).max).to be_between(80, 95) }
        it { expect(runner.commands).to be_empty }
      end
    end

    describe "on a narrow terminal" do
      let(:columns) { 60 }

      before { explain }

      it("leaves five columns free") { expect(plain_lines.map(&:length).max).to be_between(45, 55) }
    end

    describe "on a terminal too narrow for any text" do
      let(:columns) { 4 }

      before { explain }

      # Words of a paragraph: a heading never wraps, however narrow the text.
      it("still puts several words on a line") { expect(plain_lines).to include(start_with("dota builds the")) }
    end

    describe "with NO_COLOR" do
      let(:env) { { "NO_COLOR" => "1" } }

      before { explain }

      it { expect(out.string).not_to include("\e[") }
    end

    describe "into a pipe" do
      let(:out) { StringIO.new }

      before { explain }

      it { expect(out.string).not_to include("\e[") }
    end

    describe "with :less" do
      let(:formats) { [:less] }

      before { explain }

      it { expect(runner.commands).to match([["less", "-R", String]]) }
      it { expect(runner.contents.first).to include("\e[") }
      it { expect(out.string).to be_empty }
    end

    { markdown: ["dota-explanation.md", "# "], pdf: ["dota-explanation.pdf", "%PDF-"] }.each do |format, (name, start)|
      describe "with :#{format}" do
        let(:formats) { [format] }
        let(:opened) { runner.commands.first.last }

        before { explain }

        it "writes it below the scratch directory, keeps the file for the viewer, says where the file is", :aggregate_failures do
          expect(runner.commands).to match([["open", String]])
          expect(File.basename(opened)).to eq(name)
          expect(opened).to start_with(scratch)
          expect(File.binread(opened)).to start_with(start)
          expect(err.string).to include(opened)
          expect(out.string).to be_empty
        end
      end
    end

    describe "when the conversion fails" do
      let(:formats) { [:pdf] }
      let(:paths) { instance_double(Dot::Agent::Paths, explanation: File.join(scratch, "missing.adoc")) }

      it "leaves nothing behind" do
        expect { explain }.to raise_error(StandardError)
        expect(Dir.children(scratch)).to be_empty
      end
    end

    describe "when the viewer fails" do
      let(:formats) { [:markdown] }
      let(:runner) { RecordingRunner.new(error: Dot::Agent::Error.new("open exited with status 1")) }

      it "keeps the file, which the error names" do
        expect { explain }.to raise_error(Dot::Agent::Error, /status 1/)
        expect(File).to exist(runner.commands.first.last)
      end
    end

    describe "with two formats" do
      let(:formats) { %i[less pdf] }

      it { expect { explain }.to raise_error(Dot::Agent::UsageError, /--less and --pdf/) }
    end
  end

  describe ".mermaid" do
    subject(:mermaid) { described_class.mermaid(paths:, reporter:, programs:, scratch:) }

    let(:runner) { RecordingRunner.new }
    let(:programs) { described_class::Programs.new(runner:, host_os: "darwin25") }
    let(:scratch) { Dir.mktmpdir("concept-") }
    let(:opened) { runner.commands.first.last }

    after { FileUtils.remove_entry(scratch) }

    describe "when the browser opens" do
      before { mermaid }

      it { expect(runner.commands).to match([["open", String]]) }
      it { expect(File.basename(opened)).to eq("dota-concept.html") }
      it("writes it below the scratch directory") { expect(opened).to start_with(scratch) }
      it("keeps the file for the browser") { expect(File.read(opened)).to start_with("<!DOCTYPE html>") }
      it("holds every flowchart") { expect(File.read(opened)).to include("Set up a machine", "Everyday use: change, update or remove") }
      it("says where the file is") { expect(err.string).to include(opened) }
    end

    describe "when the browser fails" do
      let(:runner) { RecordingRunner.new(error: Dot::Agent::Error.new("open exited with status 1")) }

      it "keeps the file, which the error names" do
        expect { mermaid }.to raise_error(Dot::Agent::Error, /status 1/)
        expect(File).to exist(opened)
      end
    end

    describe "when the template is missing" do
      let(:paths) do
        Dot::Agent::Paths.default(env: { "DOT_AGENT_RESOURCES" => scratch }, home: "/home/alan")
      end

      before do
        FileUtils.mkdir_p(paths.concept_diagrams)
        File.write(File.join(paths.concept_diagrams, "a.mmd"), "%% title: A\nflowchart TD\n  a --> b\n")
      end

      it "leaves nothing behind" do
        expect { mermaid }.to raise_error(Dot::Agent::Error, /mermaid\.html\.erb.*reinstall dot-agent/)
        expect(Dir.children(scratch)).to eq(["concept"])
      end
    end
  end

  describe ".show" do
    before { described_class.show(paths:, out:, reporter:, env:, columns:) }

    it("prints headings in bold yellow capitals on a dark band, between blank lines") do
      expect(out.string).to start_with("\n\e[1;38;5;220;48;5;236m SET UP A MACHINE \e[0m\n\n")
      expect(out.string).to include("\n\n\e[1;38;5;220;48;5;236m EVERYDAY USE: CHANGE, UPDATE OR REMOVE \e[0m\n\n")
    end

    describe "on a terminal with true colour" do
      let(:env) { { "COLORTERM" => "truecolor" } }

      it("has the headings of the page") { expect(out.string).to start_with("\n\e[1;38;2;255;217;26;48;2;29;49;54m SET UP A MACHINE \e[0m\n\n") }
    end

    { "dota install" => :dota, "dota local commit" => :git, "dota local remove" => :destructive,
      "back to work" => :note, "GitHub repository" => :repository }.each do |label, kind|
      it("paints #{label} as #{kind}") do
        expect(out.string).to match(/\e\[#{described_class::Kinds.fetch(kind).code}m│ +#{label} +│\e\[0m/)
      end
    end

    it("explains the colours on the last line, each label on its own") do
      legend = described_class::Kinds.all.map { "\e[#{it.code}m #{it.label} \e[0m" }.join("  ")
      expect(out.string).to end_with("\n\n#{legend}\n")
    end

    it("prints nothing wider than 95 columns") do
      expect(out.string.gsub(/\e\[[\d;]*m/, "").lines(chomp: true).map(&:length).max).to be <= 95
    end

    it { expect(out.string).to include("dota local generate", "dota local remove") }
    it { expect(err.string).to be_empty }

    describe "on a terminal narrower than the drawing" do
      let(:columns) { 60 }

      it("still prints all of it") { expect(out.string.lines(chomp: true).map(&:length).max).to be > 60 }
      it { expect(err.string).to match(/60 columns.*needs \d\d/) }
    end

    describe "into a pipe" do
      let(:out) { StringIO.new }
      let(:columns) { 60 }

      it { expect(out.string).not_to include("\e") }
      it("keeps the capitals and the blank lines") { expect(out.string).to start_with("\nSET UP A MACHINE\n\n┌").and include("\n\nEVERYDAY USE: ") }
      it("has no colours to explain") { expect(out.string.rstrip).to end_with("┘") }
      it("has no terminal to warn about") { expect(err.string).to be_empty }
    end

    describe "with NO_COLOR" do
      let(:env) { { "NO_COLOR" => "", "COLORTERM" => "truecolor" } }

      it { expect(out.string).not_to include("\e[") }
      it("has no band to pad") { expect(out.string).to start_with("\nSET UP A MACHINE\n\n") }
    end
  end
end
