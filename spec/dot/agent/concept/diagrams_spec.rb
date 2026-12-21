# frozen_string_literal: true

RSpec.describe Dot::Agent::Concept::Diagrams do
  subject(:diagrams) { described_class.new(directory: paths.concept_diagrams, renderer: paths.merbmaid) }

  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/home/alan") }
  let(:drawings) { diagrams.map(&:drawing).join("\n") }

  its(:count) { is_expected.to eq(2) }
  its(:width) { is_expected.to be <= 95 }
  its(:width) { is_expected.to eq(drawings.lines(chomp: true).map(&:length).max) }
  it { expect(diagrams.map(&:title)).to eq(["Set up a machine", "Keep it in step, or leave"]) }
  it { expect(drawings).not_to match(/ $/) }

  # A box is only as readable as its label: each must survive whole, on one line.
  ["dota local generate", "dota configure", "dota install", "dota local clone", "dota hooks", "dota refresh",
   "dota configure --edit", "dota local commit", "dota local push", "dota local remove", "work with your agents",
   "a private GitHub repository"].each do |label|
    it("draws a box for #{label}") { expect(drawings).to match(/[│┤] [^│]*#{label}\s+[│├]/) }
  end

  it("loads the vendored merbmaid") do
    drawings
    expect(Object.const_source_location(:Merbmaid).first).to start_with(File.dirname(paths.merbmaid))
  end
end
