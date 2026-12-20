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

  # The executable runs the Launcher in this process, which ends in Kernel.exit.
  describe "exe/dota" do
    subject(:run_executable) { load executable_path }

    let(:executable_path) { File.expand_path("../../exe/dota", __dir__) }

    before { stub_const("ARGV", ["version"]) }

    it "prints the version and exits with status 0" do
      expect { run_executable }
        .to output("#{described_class::VERSION}\n").to_stdout
        .and raise_error(an_instance_of(SystemExit).and(have_attributes(status: 0)))
    end
  end

  describe "the library loader" do
    subject { described_class.constants }

    it { is_expected.to include(:Launcher, :Paths, :Selection, :CLI) }
  end
end
