# frozen_string_literal: true

RSpec.describe Dot::Agent::Configure::Extras do
  subject(:extras) { described_class.new(shipped: [example], agents: %w[claude codex]).call(configuration) }

  let(:example) do
    { "agents" => [], "executables" => [{ "name" => "lint" }], "sources" => [{ "name" => "bundled" }, { "name" => "vendor", "repo" => "https://example.com/vendor", "include_skills" => "/a/" }] }
  end

  describe "with only what the shipped configuration names" do
    let(:configuration) do
      { "agents" => [{ "name" => "claude" }], "executables" => [{ "name" => "lint" }], "sources" => [{ "name" => "bundled" }] }
    end

    it { is_expected.to eq([]) }
  end

  describe "with sections added by hand" do
    let(:configuration) do
      { "agents" => [{ "name" => "eliza" }], "executables" => [{ "name" => "lint" }, { "name" => "fmt" }],
        "sources" => [{ "name" => "mine" }, "junk"], "notes" => "mine" }
    end

    it { is_expected.to eq(%w[notes agents/eliza executables/fmt sources/mine]) }
  end

  describe "with a shipped source whose filters differ, as `configure` itself writes them" do
    let(:configuration) { { "sources" => [{ "name" => "vendor", "repo" => "https://example.com/vendor", "exclude_skills" => "/b/" }] } }

    it { is_expected.to eq([]) }
  end

  describe "with entries added by hand under a shipped name" do
    let(:configuration) do
      { "executables" => [{ "name" => "lint", "installer" => "mine" }], "sources" => [{ "name" => "vendor", "repo" => "https://example.com/mine" }] }
    end

    it { is_expected.to eq(%w[executables/lint sources/vendor]) }
  end

  describe "with a list that is not a list" do
    let(:configuration) { { "sources" => "bundled" } }

    it { is_expected.to eq([]) }
  end

  describe "with something that is not a configuration" do
    let(:configuration) { "nonsense" }

    it { is_expected.to eq([]) }
  end
end
