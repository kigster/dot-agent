# frozen_string_literal: true

RSpec.describe Dot::Agent do
  describe "::VERSION" do
    subject(:version) { described_class::VERSION }

    it { is_expected.to match(/\A\d+\.\d+\.\d+\z/) }
    it { is_expected.to be_frozen }
  end

  describe "::Error" do
    subject(:error_class) { described_class::Error }

    its(:superclass) { is_expected.to eq(StandardError) }
  end
end
