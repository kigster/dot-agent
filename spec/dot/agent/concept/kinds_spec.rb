# frozen_string_literal: true

require_relative "../../../support/wcag_contrast"

RSpec.describe Dot::Agent::Concept::Kinds do
  include WcagContrast

  it { expect(described_class.all.map(&:name)).to eq(%i[dota git destructive note repository]) }
  it("gives each its own background") { expect(described_class.all.map(&:background).uniq.size).to eq(5) }
  it("meets WCAG AA for text") { expect(described_class.all.map { contrast(it.foreground.hex, it.background.hex) }).to all(be >= 4.5) }
  it { expect { described_class.fetch("nite") }.to raise_error(Dot::Agent::Error, /unknown kind "nite"; .*destructive/) }

  describe "a destructive command" do
    subject(:destructive) { described_class.fetch(:destructive) }

    its(:'foreground.hex') { is_expected.to eq("#ffffff") }
    its(:'background.hex') { is_expected.to eq("#af0000") }
    its(:code) { is_expected.to eq("38;5;231;48;5;124") }
  end

  describe "a kind on a light background" do
    subject { described_class.fetch(:note) }

    its(:'foreground.hex') { is_expected.to eq("#000000") }
    its(:'background.hex') { is_expected.to eq("#d0d0d0") }
  end
end
