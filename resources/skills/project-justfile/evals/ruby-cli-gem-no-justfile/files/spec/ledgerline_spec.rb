# frozen_string_literal: true

RSpec.describe Ledgerline do
  subject(:balances) { described_class.balances(["food 12.50", "rent 900", "food 7.50"]) }

  it { is_expected.to eq("food" => 20.0, "rent" => 900.0) }
end
