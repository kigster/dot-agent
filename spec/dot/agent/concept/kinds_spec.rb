# frozen_string_literal: true

RSpec.describe Dot::Agent::Concept::Kinds do
  # @param hex [String] "#rrggbb"
  # @return [Float] the relative luminance WCAG 2 defines
  def luminance(hex)
    hex.scan(/\h\h/).map { it.hex / 255.0 }.map { it <= 0.04045 ? it / 12.92 : ((it + 0.055) / 1.055)**2.4 }
       .zip([0.2126, 0.7152, 0.0722]).sum { |channel, weight| channel * weight }
  end

  # @param kind [Dot::Agent::Concept::Kinds::Kind]
  # @return [Float] the contrast ratio of its text
  def contrast(kind)
    darker, lighter = [kind.foreground, kind.background].map { luminance(it.hex) }.sort
    (lighter + 0.05) / (darker + 0.05)
  end

  it { expect(described_class.all.map(&:name)).to eq(%i[dota git destructive note repository]) }
  it("gives each its own background") { expect(described_class.all.map(&:background).uniq.size).to eq(5) }
  it("meets WCAG AA for text") { expect(described_class.all.map { contrast(it) }).to all(be >= 4.5) }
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
