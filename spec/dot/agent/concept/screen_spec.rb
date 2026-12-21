# frozen_string_literal: true

RSpec.describe Dot::Agent::Concept::Screen do
  subject { described_class.columns(out, console:) }

  let(:out) { StringIO.new }
  let(:console) { instance_double(IO, winsize: [40, columns]) }

  describe "when the output is a terminal" do
    let(:out) { instance_double(IO, tty?: true, winsize: [40, 60]) }
    let(:columns) { 132 }

    it { is_expected.to eq(60) }
  end

  describe "when the output is a pipe on a terminal" do
    let(:columns) { 132 }

    it { is_expected.to eq(132) }
  end

  describe "with a pseudo-terminal that reports no size" do
    let(:columns) { 0 }

    it { is_expected.to eq(80) }
  end

  describe "without a terminal" do
    let(:console) { nil }

    it { is_expected.to eq(80) }
  end
end
