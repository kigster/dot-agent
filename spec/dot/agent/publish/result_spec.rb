# frozen_string_literal: true

RSpec.describe Dot::Agent::Publish::Result do
  subject(:result) { described_class.new(status:, out:, err:) }

  let(:status) { instance_double(Process::Status, success?: true) }
  let(:out) { "standard out\n" }
  let(:err) { "" }

  it { is_expected.to be_success }
  its(:detail) { is_expected.to eq("standard out") }

  describe "when STDERR has something to say" do
    let(:err) { "fatal: could not read from https://alan:s3cret@git.example.com/x\n" }

    its(:detail) { is_expected.to eq("fatal: could not read from https://***@git.example.com/x") }
  end

  describe "when what it said is no UTF-8" do
    let(:err) { "fatal: \xFF\n" }

    its(:detail) { is_expected.to eq("fatal: ?") }
  end
end
