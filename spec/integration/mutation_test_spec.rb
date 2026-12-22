# frozen_string_literal: true

require_relative "../../integration/mutation_test"

# `bin/integration-mutations` takes minutes, so these examples cover only how
# it reads a transcript, and that its list names real steps and files.
RSpec.describe Integration::MutationTest do
  describe ".checks" do
    subject(:checks) { described_class.checks(transcript, "FAILED") }

    let(:transcript) do
      <<~TEXT
          FAILED  dota is the one this gem installed
        # 3/12 install puts everything the configuration names in place
          ok  Claude finds every skill
          FAILED  ~/AGENTS.md is the one AGENTS.md
      TEXT
    end

    it { is_expected.to eq([["setup", "dota is the one this gem installed"], ["install", "~/AGENTS.md is the one AGENTS.md"]]) }
  end

  describe "the mutations" do
    subject(:mutations) { Integration::MUTATIONS }

    it { expect(mutations.map(&:step).uniq - ["setup"]).to match_array(Integration::Journey::STEPS) }
    it { expect(mutations.map { File.join(described_class::ROOT, it.file) }.uniq).to all(satisfy { File.file?(it) }) }
  end
end
