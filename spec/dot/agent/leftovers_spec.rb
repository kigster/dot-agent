# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::Leftovers do
  subject(:names) do
    described_class.settle(dir)
    Dir.children(dir).sort
  end

  let(:dir) { Dir.mktmpdir("leftovers") }
  let(:over) { Process.wait2(fork { exit!(0) }).first }
  let(:left) { [".one.dot-agent-#{pid}", ".two.dot-agent-#{pid}-replaced"] }

  before { left.each { FileUtils.mkdir_p(File.join(dir, it)) } }
  after { FileUtils.rm_rf(dir) }

  describe "when the run that left them is over" do
    let(:pid) { over }

    it("removes the half copy and puts back the one set aside") { is_expected.to eq(%w[two]) }

    describe "and something took the place" do
      before { FileUtils.mkdir_p(File.join(dir, "two", "new")) }

      it { is_expected.to eq(%w[two]) }
      it { expect { names }.not_to(change { Dir.children(File.join(dir, "two")) }) }
    end
  end

  describe "when that run is still going" do
    let(:pid) { Process.ppid }

    it("leaves both to it") { is_expected.to eq(left) }
  end
end
