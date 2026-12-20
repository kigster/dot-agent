# frozen_string_literal: true

RSpec.describe Dot::Agent::Error do
  subject(:error) { described_class.new("boom") }

  its(:exit_code) { is_expected.to eq(1) }
  its(:message) { is_expected.to eq("boom") }

  describe "the subclasses" do
    subject(:exit_codes) do
      { Dot::Agent::UsageError => 64,
        Dot::Agent::ConfigError => 78,
        Dot::Agent::Interrupted => 130,
        Dot::Agent::Selection::Conflict => 2 }.to_h { |klass, _| [klass, klass.new.exit_code] }
    end

    it do
      expect(exit_codes).to eq(Dot::Agent::UsageError => 64, Dot::Agent::ConfigError => 78,
                               Dot::Agent::Interrupted => 130, Dot::Agent::Selection::Conflict => 2)
    end

    it { expect(Dot::Agent::UsageError.ancestors).to include(described_class) }
    it { expect(Dot::Agent::ConfigError.ancestors).to include(described_class) }
    it { expect(Dot::Agent::Interrupted.ancestors).to include(described_class) }
    it { expect(Dot::Agent::Selection::Conflict.ancestors).to include(Dot::Agent::UsageError) }
  end
end
