# frozen_string_literal: true

RSpec.describe Dot::Agent::Configure::Shaper do
  subject(:configuration) { described_class.new(example:, blocks:, topics:).call(answers) }

  let(:bundled) { { "name" => "bundled", "type" => "skills", "bundled" => true } }
  let(:example) { { "agents" => [], "executables" => [], "sources" => [bundled] } }
  let(:skills) { %w[alpha postgres-lax postgres-strict] }
  let(:blocks) { Dot::Agent::Configure::Blocks.from(example:, skills:) }
  let(:topics) { Dot::Agent::Configure::Topics.new("agents" => {}) }
  let(:dropped) { %w[postgres-lax postgres-strict] }
  let(:answers) do
    Dot::Agent::Configure::Answers.new(flows: ["manual"], choices: dropped.to_h { ["skills/#{it}", "drop"] }, agents: [])
  end
  let(:exclusion) { configuration.fetch("sources").first.fetch("exclude_skills") }

  describe "dropping some of the bundled skills" do
    it("writes their names as they are") { expect(exclusion).to eq("/\\A(?:postgres-lax|postgres-strict)\\z/") }

    it "excludes exactly those skills" do
      pattern = Dot::Agent::Sources::Pattern.compile(exclusion, "bundled", "exclude_skills")
      expect(skills.grep(pattern)).to eq(dropped)
    end
  end

  describe "dropping a skill whose name holds a pattern character" do
    let(:skills) { %w[alpha c++] }
    let(:dropped) { %w[c++] }

    it { expect(exclusion).to eq("/\\A(?:c\\+\\+)\\z/") }
  end

  describe "when the shipped bundled source excludes skills of its own" do
    let(:bundled) { { "name" => "bundled", "type" => "skills", "bundled" => true, "exclude_skills" => "/\\Adraft-/i" } }
    let(:skills) { %w[alpha postgres-lax postgres-strict Draft-one] }

    it("keeps that exclusion and adds the dropped names") { expect(exclusion).to eq("/(?i:\\Adraft-)|\\A(?:postgres-lax|postgres-strict)\\z/") }

    it "excludes both" do
      pattern = Dot::Agent::Sources::Pattern.compile(exclusion, "bundled", "exclude_skills")
      expect(skills.grep(pattern)).to eq(%w[postgres-lax postgres-strict Draft-one])
    end
  end

  describe "when the shipped exclusion is written without slashes" do
    let(:bundled) { { "name" => "bundled", "type" => "skills", "bundled" => true, "exclude_skills" => "^draft-" } }

    it { expect(exclusion).to eq("/(?:^draft-)|\\A(?:postgres-lax|postgres-strict)\\z/") }
  end

  describe "dropping every bundled skill" do
    let(:dropped) { skills }

    it("drops the source") { expect(configuration.fetch("sources")).to eq([]) }
  end
end
