# frozen_string_literal: true

# A trap handler cannot take a mutex, which is what `let` does, so it logs
# into a queue that exists before the example starts.
HUP_LOG = Queue.new unless defined?(HUP_LOG)

RSpec.describe Dot::Agent::Checkout::Shield do
  describe ".hold" do
    let(:received) { HUP_LOG.size }

    before { HUP_LOG.clear }

    around do |example|
      original = Signal.trap("HUP") { HUP_LOG << :hup }
      example.run
    ensure
      Signal.trap("HUP", original || "DEFAULT")
    end

    it "returns what the block returns" do
      expect(described_class.hold { :done }).to eq(:done)
    end

    it "ignores a signal sent meanwhile" do
      described_class.hold do
        Process.kill("HUP", Process.pid)
        sleep 0.1
      end
      expect(received).to eq(0)
    end

    it "brings the earlier handler back" do
      described_class.hold { nil }
      Process.kill("HUP", Process.pid)
      sleep 0.1
      expect(received).to eq(1)
    end

    it "falls back to the default handler when none was reported" do
      allow(Signal).to receive(:trap).and_call_original
      allow(Signal).to receive(:trap).with("HUP", "IGNORE").and_return(nil)
      described_class.hold { nil }
      expect(Signal).to have_received(:trap).with("HUP", "DEFAULT")
    end
  end
end
