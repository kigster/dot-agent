# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::Concept::Diagrams do
  subject(:diagrams) { described_class.new(directory: paths.concept_diagrams, renderer: paths.merbmaid) }

  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/home/alan") }
  let(:drawings) { diagrams.map(&:drawing).join("\n") }

  its(:count) { is_expected.to eq(3) }
  its(:width) { is_expected.to be <= 95 }
  its(:width) { is_expected.to eq(drawings.lines(chomp: true).map(&:length).max) }

  it "titles them" do
    expect(diagrams.map(&:title)).to eq(["Set up a machine", "Everyday use: change, update or remove",
                                         "Optional: bring in the skills you already have"])
  end

  it { expect(drawings).not_to match(/ $/) }

  it("gives the source of what it draws") do
    expect(diagrams.flowcharts.map(&:source)).to eq(Dir.glob(File.join(paths.concept_diagrams, "*.mmd")).map { File.read(it) })
  end

  # A box is only as readable as its label: each must survive whole, on one line.
  ["dota local generate", "dota configure", "dota install", "dota local clone", "dota hooks", "dota refresh",
   "dota configure --edit", "dota local commit", "dota local push", "dota local pull", "dota local remove",
   "work with your agents",
   "dota local gather", "dota local purge", "--reset-my-environment", "you stop using dota"].each do |label|
    it("draws a box for #{label}") { expect(drawings).to match(/[│┤] [^│]*#{label}\s+[│├]/) }
  end

  it("draws a second machine pulling the profile, then installing it, straight down from the repository") do
    column = diagrams.to_a[1].drawing.lines(chomp: true).map { it[0, 27].to_s.delete("│┌┐└┘├┤─┬▼").strip }.reject(&:empty?)
    expect(column.last(7)).to eq(["updates", "private GitHub", "repository", "on another machine", "dota local pull", "dota install", "back to work"])
  end

  it("draws every box as wide as the others") { expect(drawings.scan(/┌[─┴]+┐/).map(&:length).uniq).to eq([27]) }

  it("wraps a label that does not fit, and centres each line") do
    expect(drawings).to match(/│ your profile: a private │\n.*│    GitHub repository    │/)
  end

  it("draws a box no arrow reaches, as wide as the others") do
    expect(diagrams.to_a.last.drawing).to start_with("#{(["┌#{"─" * 25}┐"] * 3).join("    ")}\n").and match(/│    dota local purge     │$/)
  end

  # A blank line ends a branch, and the page draws each branch by itself.
  it("shares no box between two branches") do
    diagrams.flowcharts.each do |flowchart|
      ids = flowchart.source.split("\n\n").drop(1).map { it.scan(/^ *(\w+)|(?:-->|\|) (\w+)/).flatten.compact.uniq }
      expect(ids.flatten).not_to be_empty
      expect(ids.flatten.tally.values).to all(eq(1))
    end
  end

  describe "painted" do
    subject(:painted) { diagrams.flat_map(&:lines).map { |runs| runs.map { |text, kind| kind ? "<#{kind}>#{text}" : text }.join }.join("\n") }

    it { is_expected.to include("<git>│    dota local commit    │", "<git>│     dota local pull     │", "<note>│  work with your agents  │", "<repository>│    GitHub repository    │") }
    it { is_expected.to include("<dota>│    dota local gather    │", "<destructive>│    dota local remove    │", "<destructive>│    dota local purge     │") }
    it("paints the border as well") { is_expected.to start_with("<git>┌─────────────────────────┐") }
  end

  describe "with a directory of its own" do
    subject(:titles) { described_class.new(directory:, renderer:).map(&:title) }

    let(:directory) { Dir.mktmpdir("diagrams-") }
    let(:renderer) { paths.merbmaid }

    after { FileUtils.remove_entry(directory) }

    describe "that holds no flowchart" do
      it { expect { titles }.to raise_error(Dot::Agent::Error, /no flowcharts in #{Regexp.escape(directory)}/) }
    end

    describe "with a flowchart that has no title" do
      before { File.write(File.join(directory, "plain.mmd"), "flowchart TD\n  a --> b\n") }

      it { expect { titles }.to raise_error(Dot::Agent::Error, /plain\.mmd has no `%% title:` line/) }
    end

    { "no kind" => ["a[ one ] --> b[ two ]:::note", /"one" has no kind.*:::dota/],
      "a kind nobody knows" => ["a[ one ]:::nite --> b[ two ]:::note", /unknown kind "nite"/],
      "too long a label" => ["a[ #{"word " * 20}]:::note --> b[ two ]:::note", /does not fit/],
      "no label" => ["a --> b[ two ]:::note", /box a has no label/],
      "only a kind" => ["a:::note --> b[ two ]:::note", /box a has no label/],
      "wide characters" => ["a[ 日本語 ]:::note --> b[ two ]:::note", /one column/],
      "an escape code" => ["a[ \e[31mred ]:::note --> b[ two ]:::note", /one column/],
      "a control character" => ["a[ o\ane ]:::note --> b[ two ]:::note", /one column/],
      "too long a word" => ["a[ #{"w" * 24} ]:::note --> b[ two ]:::note", /does not fit/] }.each do |fault, (edge, message)|
      describe "with a box that has #{fault}" do
        before { File.write(File.join(directory, "a.mmd"), "%% title: A\nflowchart TD\n  #{edge}\n") }

        it { expect { titles }.to raise_error(Dot::Agent::Error, message) }
      end
    end

    describe "with labels of one, two and three lines" do
      subject(:drawings) { described_class.new(directory:, renderer:).map(&:drawing) }

      before do
        File.write(File.join(directory, "a.mmd"), <<~MERMAID)
          %% title: A
          flowchart TD
            one[ one ]:::note --> below[ below ]:::note
            two[ the first line is this and a second ]:::note
            three[ the first line is this and the second is this and a third ]:::note
        MERMAID
      end

      it("makes a row as high as its longest label, and centres the others in it") { expect(drawings).to eq([<<~TEXT.chomp]) }
        ┌─────────────────────────┐    ┌─────────────────────────┐    ┌─────────────────────────┐
        │                         │    │ the first line is this  │    │ the first line is this  │
        │           one           │    │      and a second       │    │ and the second is this  │
        │                         │    │                         │    │       and a third       │
        └────────────┬────────────┘    └─────────────────────────┘    └─────────────────────────┘
                     │
                     ▼
        ┌─────────────────────────┐
        │          below          │
        └─────────────────────────┘
      TEXT
    end

    describe "when the renderer is missing" do
      let(:renderer) { File.join(directory, "missing.rb") }

      before { File.write(File.join(directory, "a.mmd"), "%% title: A\nflowchart TD\n  a[ one ]:::note\n") }

      it { expect { titles }.to raise_error(Dot::Agent::Error, /cannot load .*missing\.rb.*reinstall dot-agent/) }
    end
  end

  it("loads the vendored merbmaid") do
    drawings
    expect(Object.const_source_location(:Merbmaid).first).to start_with(File.dirname(paths.merbmaid))
  end
end
