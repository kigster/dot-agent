# frozen_string_literal: true

RSpec.describe Dot::Agent::Concept::LineWrapper do
  subject { described_class.wrap(text, 7) }

  describe "words that fill the line exactly" do
    let(:text) { "one two three" }

    it { is_expected.to eq(["one two", "three"]) }
  end

  describe "coloured words" do
    let(:text) { "one \e[32mtwo\e[0m three" }

    it { is_expected.to eq(["one \e[32mtwo\e[0m", "three"]) }
  end

  describe "characters two columns wide" do
    let(:text) { "one 界界 three" }

    it { is_expected.to eq(["one", "界界", "three"]) }
  end

  describe "a word longer than the line" do
    let(:text) { "at https://example.com now" }

    it { is_expected.to eq(["at", "https://example.com", "now"]) }
  end

  describe "a line break" do
    let(:text) { "a\nb" }

    it { is_expected.to eq(%w[a b]) }
  end

  describe "no text" do
    let(:text) { "" }

    it { is_expected.to eq([]) }
  end
end
