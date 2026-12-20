# frozen_string_literal: true

RSpec.describe Dot::Agent, "executable" do
  subject(:run_executable) { load executable_path }

  let(:executable_path) { File.expand_path("../../exe/dot-agent", __dir__) }
  let(:expected_banner) { /\Adot-agent #{Regexp.escape(described_class::VERSION)}: / }

  describe "when run without arguments" do
    it { expect { run_executable }.to output(expected_banner).to_stdout }
  end
end
