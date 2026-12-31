# frozen_string_literal: true

RSpec.describe Dot::Agent::Configure::Flows do
  { "ruby" => %w[ruby], "claude-code, ruby,ruby" => %w[ruby claude-code], "manual" => %w[manual], "minimal,minimal" => %w[minimal] }.each do |value, names|
    it("reads #{value.inspect}") { expect(described_class.parse(value)).to eq(names) }
  end

  { "ruby,cobol" => /--flow ruby,cobol: "cobol": expected some of ruby, python/, "" => /expected one or more of ruby/,
    "ruby,manual" => /manual is a whole configuration/, "minimal,curated" => /minimal is a whole configuration/ }.each do |value, message|
    it("refuses #{value.inspect}") { expect { described_class.parse(value) }.to raise_error(Dot::Agent::UsageError, message) }
  end
end
