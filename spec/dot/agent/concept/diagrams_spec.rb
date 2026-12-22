# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::Concept::Diagrams do
  subject(:diagrams) { described_class.new(directory: paths.concept_diagrams, renderer: paths.merbmaid) }

  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/home/alan") }
  let(:drawings) { diagrams.map(&:drawing).join("\n") }

  its(:count) { is_expected.to eq(2) }
  its(:width) { is_expected.to be <= 95 }
  its(:width) { is_expected.to eq(drawings.lines(chomp: true).map(&:length).max) }
  it { expect(diagrams.map(&:title)).to eq(["Set up a machine", "Keep it in step, or leave"]) }
  it { expect(drawings).not_to match(/ $/) }

  it("gives the source of what it draws") do
    expect(diagrams.flowcharts.map(&:source)).to eq(Dir.glob(File.join(paths.concept_diagrams, "*.mmd")).map { File.read(it) })
  end

  # A box is only as readable as its label: each must survive whole, on one line.
  ["dota local generate", "dota configure", "dota install", "dota local clone", "dota hooks", "dota refresh",
   "dota configure --edit", "dota local commit", "dota local push", "dota local remove", "work with your agents",
   "a private GitHub repository"].each do |label|
    it("draws a box for #{label}") { expect(drawings).to match(/[│┤] [^│]*#{label}\s+[│├]/) }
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

    describe "when the renderer is missing" do
      let(:renderer) { File.join(directory, "missing.rb") }

      before { File.write(File.join(directory, "a.mmd"), "%% title: A\nflowchart TD\n  a --> b\n") }

      it { expect { titles }.to raise_error(Dot::Agent::Error, /cannot load .*missing\.rb.*reinstall dot-agent/) }
    end
  end

  it("loads the vendored merbmaid") do
    drawings
    expect(Object.const_source_location(:Merbmaid).first).to start_with(File.dirname(paths.merbmaid))
  end
end
