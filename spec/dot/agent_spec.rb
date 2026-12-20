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

  describe "exe/dot-agent" do
    subject(:run_executable) { load executable_path }

    let(:executable_path) { File.expand_path("../../exe/dot-agent", __dir__) }
    let(:expected_banner) { /\Adot-agent #{Regexp.escape(described_class::VERSION)}: / }

    describe "when run without arguments" do
      it { expect { run_executable }.to output(expected_banner).to_stdout }
    end
  end
end
