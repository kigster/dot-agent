# frozen_string_literal: true

require_relative "../../../support/wcag_contrast"

RSpec.describe Dot::Agent::Concept::Heading do
  include WcagContrast

  describe ".code" do
    subject(:code) { described_class.code(env) }

    let(:palette) { "1;38;5;220;48;5;236" }

    %w[truecolor 24bit].each do |value|
      describe "with COLORTERM=#{value}" do
        let(:env) { { "COLORTERM" => value } }

        it { is_expected.to eq("1;38;2;255;217;26;48;2;29;49;54") }
      end
    end

    [{}, { "COLORTERM" => "" }, { "COLORTERM" => "yes" }].each do |variables|
      describe "with #{variables}" do
        let(:env) { variables }

        it { is_expected.to eq(palette) }
      end
    end
  end

  describe "its colours" do
    let(:page) { File.read(Dot::Agent::Paths.default(env: {}, home: "/home/alan").concept_page) }
    let(:rule) { page[/^h2 \{(.*?)^\}/m, 1] }

    it("are those of the page") { expect(rule).to include("background: #{described_class::BACKGROUND};", "color: #{described_class::FOREGROUND};") }

    { FOREGROUND: :PALETTE_FOREGROUND, BACKGROUND: :PALETTE_BACKGROUND }.each do |exact, nearest|
      it "come closest to #{exact} in the palette with #{nearest}" do
        expect((16..255).map { Dot::Agent::Concept::PaletteColor.new(index: it) }.min_by { distance(it.hex, described_class.const_get(exact)) })
          .to eq(described_class.const_get(nearest))
      end
    end

    it("can be read") { expect(contrast(described_class::FOREGROUND, described_class::BACKGROUND)).to be >= 7 }

    it("can be read in the palette too") do
      expect(contrast(described_class::PALETTE_FOREGROUND.hex, described_class::PALETTE_BACKGROUND.hex)).to be >= 7
    end
  end

  # @param one [String] "#rrggbb"
  # @param other [String]
  # @return [Integer] the squared distance between them
  def distance(one, other) = one.scan(/\h\h/).zip(other.scan(/\h\h/)).sum { |left, right| (left.hex - right.hex)**2 }
end
