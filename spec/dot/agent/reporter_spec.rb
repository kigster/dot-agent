# frozen_string_literal: true

require "stringio"

RSpec.describe Dot::Agent::Reporter do
  subject(:output) { err.string }

  let(:err) { StringIO.new }
  let(:reporter) { described_class.new(err:, color:) }
  let(:color) { false }

  before do
    reporter.ok("copied")
    reporter.note("nothing to do")
    reporter.warn("odd")
    reporter.bad("broke")
  end

  it { is_expected.to eq("  ✓ copied\n  · nothing to do\n  ! odd\n  ✗ broke\n") }

  describe "when colour is on" do
    let(:color) { true }

    it { is_expected.to include("\e[32m✓\e[0m copied") }
    it { is_expected.to include("\e[31m✗\e[0m broke") }
  end

  describe "a line that holds a URL with a password" do
    before { reporter.note("bt would run: curl https://alan:s3cret@example.com/bt | sh") }

    it { is_expected.to include("bt would run: curl https://***@example.com/bt | sh\n") }
  end

  describe "the default colour setting" do
    subject { described_class.new(err:).color }

    it { is_expected.to be(false) }
  end
end
