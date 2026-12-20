# frozen_string_literal: true

require_relative "ledgerline/version"

# Totals the amounts in a plain-text ledger.
module Ledgerline
  # @param lines [Enumerable<String>] lines of "account amount"
  # @return [Hash{String => Float}] the balance of each account
  def self.balances(lines)
    lines.each_with_object(Hash.new(0.0)) do |line, totals|
      account, amount = line.split
      next if account.nil? || amount.nil?

      totals[account] += Float(amount)
    end
  end
end
