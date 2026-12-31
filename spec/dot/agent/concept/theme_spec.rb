# frozen_string_literal: true

require_relative "../../../support/wcag_contrast"

RSpec.describe Dot::Agent::Concept::Theme do
  include WcagContrast

  let(:page) { File.read(Dot::Agent::Paths.default(env: {}, home: "/home/alan").concept_page) }
  let(:nearest) { described_class::COLORS.transform_values { Dot::Agent::Concept::PaletteColor.nearest(it).hex } }

  it "has the colours of the page in the dark" do
    dark = page.scan(/^  --(\w+): light-dark\(#\h{6}, (#\h{6})\);/).to_h { |name, hex| [name.to_sym, hex] }
    expect(dark).to include(described_class::COLORS)
  end

  %w[truecolor 24bit].each do |value|
    it("is exact with COLORTERM=#{value}") { expect(described_class.new({ "COLORTERM" => value }).code(:signal, :panel)).to eq("38;2;255;217;26;48;2;27;25;99") }
  end

  [{}, { "COLORTERM" => "" }, { "COLORTERM" => "yes" }].each do |env|
    it("takes the nearest of the 256 colours with #{env}") { expect(described_class.new(env).code(:signal, :panel)).to match(/\A38;5;220;48;5;1[78]\z/) }
  end

  it("can be bold") { expect(described_class.new({}).code(:ink, :paper, bold: true)).to start_with("1;38;5;") }

  it "can be read, exact and in the palette" do
    [described_class::COLORS, nearest].each do |colors|
      pairs = %i[ink quiet signal dota].product(%i[paper panel]).map { |text, ground| contrast(colors.fetch(text), colors.fetch(ground)) }
      expect(pairs).to all(be >= 4.5)
      expect(contrast(colors.fetch(:edge), colors.fetch(:panel))).to be >= 3
    end
  end
end
