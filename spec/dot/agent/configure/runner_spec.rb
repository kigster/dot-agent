# frozen_string_literal: true

RSpec.describe Dot::Agent::Configure::Runner do
  subject(:runner) { described_class.new(spawner:) }

  let(:spawner) { Process.method(:spawn) }

  describe "a program that exits cleanly" do
    it { expect { runner.call(%w[true file]) }.not_to raise_error }
  end

  describe "a program that exits with an error" do
    it { expect { runner.call(["sh", "-c", "exit 4", "file"]) }.to raise_error(Dot::Agent::Error, /exited with status 4/) }
  end

  describe "a program killed by a signal" do
    it { expect { runner.call(["sh", "-c", "kill -9 $$", "file"]) }.to raise_error(Dot::Agent::Error, /status 9/) }
  end

  describe "a program that does not exist" do
    it { expect { runner.call(%w[no-such-editor-here file]) }.to raise_error(Dot::Agent::UsageError, /cannot run no-such-editor-here/) }
  end

  describe "Ctrl-C while the program runs" do
    let(:spawner) { ->(*) { raise Interrupt } }

    it { expect { runner.call(%w[vim file]) }.to raise_error(Dot::Agent::Interrupted, /vim was open/) }

    it { expect { runner.call(%w[vim file]) }.to raise_error(have_attributes(exit_code: 130)) }
  end
end
