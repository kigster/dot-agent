# frozen_string_literal: true

RSpec.describe Dot::Agent::Configure::Merger do
  subject(:merged) { described_class.new.call(documents) }

  let(:own) { { "name" => "own", "type" => "skills", "local" => "src/skills" } }
  let(:documents) { filters.map { |filter| { "agents" => [], "executables" => [{ "name" => "uv" }], "sources" => [{ "name" => "up", **filter }, own] } } }
  let(:filters) { [{ "include_skills" => "/\\A(a|b-c)\\z/" }, { "include_skills" => "/\\Ad\\z/" }] }
  let(:source) { Dot::Agent::Sources::Source.from_yaml(merged["sources"].first.merge("type" => "skills", "repo" => "https://example.invalid/up")) }

  it "holds each entry once, the profile's own source last" do
    expect(merged).to eq("agents" => [], "executables" => [{ "name" => "uv" }],
                         "sources" => [{ "name" => "up", "include_skills" => "/\\A(a|b-c|d)\\z/" }, own])
  end

  describe "a source that one of them takes whole" do
    let(:filters) { [{ "include_skills" => "/\\Aa\\z/" }, {}] }

    it("is taken whole") { expect(merged["sources"].first).to eq("name" => "up") }
  end

  describe "filters that are no lists of names" do
    let(:filters) { [{ "include_skills" => "/^GO/i" }, { "include_skills" => "rust$" }] }

    it("admits what either does") { expect(%w[go-x a-rust GOx RUST x].select { source.wants?("skills", it) }).to eq(%w[go-x a-rust GOx]) }
  end

  describe "one name for two things" do
    let(:filters) { [{ "repo" => "https://example.invalid/a" }, { "repo" => "https://example.invalid/b" }] }

    it { expect { merged }.to raise_error(Dot::Agent::ConfigError, /up is not the same in the configurations you picked/) }
  end

  describe "exclusions that differ" do
    let(:filters) { [{ "exclude_skills" => "a" }, { "exclude_skills" => "b" }] }

    it("does not guess") { expect { merged }.to raise_error(Dot::Agent::ConfigError) }
  end

  it("leaves one configuration as it is") { expect(described_class.new.call(documents.first(1))).to equal(documents.first) }
end
