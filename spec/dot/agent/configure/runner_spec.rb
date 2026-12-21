# frozen_string_literal: true

RSpec.describe Dot::Agent::Configure::Runner do
  subject(:run) { -> { described_class.new.call(argv) } }

  describe "a program that exits cleanly" do
    let(:argv) { %w[true file] }

    it { expect { run.call }.not_to raise_error }
  end

  describe "a program that exits with an error" do
    let(:argv) { ["sh", "-c", "exit 4", "file"] }

    it { expect { run.call }.to raise_error(Dot::Agent::Error, "sh exited with status 4; the file was not validated") }
  end

  describe "with a consequence of the caller's own" do
    subject(:run) { -> { described_class.new(consequence: "drop --less").call(argv) } }

    describe "after a failure" do
      let(:argv) { ["sh", "-c", "exit 4", "file"] }

      it { expect { run.call }.to raise_error(Dot::Agent::Error, "sh exited with status 4; drop --less") }
    end

    describe "after an interruption" do
      let(:argv) { ["sh", "-c", "kill -INT $$", "file"] }

      it { expect { run.call }.to raise_error(Dot::Agent::Interrupted, "interrupted while sh was open; drop --less") }
    end

    describe "when the program does not exist" do
      let(:argv) { %w[/no/such/pager file] }

      it { expect { run.call }.to raise_error(Dot::Agent::UsageError, /cannot run.*; drop --less\z/) }
    end
  end

  describe "a program killed by a signal" do
    let(:argv) { ["sh", "-c", "kill -KILL $$", "file"] }

    it { expect { run.call }.to raise_error(Dot::Agent::Error, /was terminated by signal KILL/) }
  end

  describe "a program that interrupts itself" do
    let(:argv) { ["sh", "-c", "kill -INT $$", "file"] }

    it { expect { run.call }.to raise_error(Dot::Agent::Interrupted, /interrupted while sh was open/) }
    it { expect { run.call }.to raise_error(have_attributes(exit_code: 130)) }
  end

  describe "a program that does not exist" do
    let(:argv) { %w[/no/such/editor file] }

    it { expect { run.call }.to raise_error(Dot::Agent::UsageError, %r{cannot run "/no/such/editor"}) }
  end

  describe "a program that is not executable" do
    let(:argv) { [File.join(Dir.mktmpdir("runner-"), "plain"), "file"] }

    before do
      File.write(argv.first, "")
      FileUtils.chmod(0o644, argv.first)
    end

    after { FileUtils.remove_entry(File.dirname(argv.first)) }

    it { expect { run.call }.to raise_error(Dot::Agent::UsageError, /cannot run/) }
  end

  describe "a program below something that is not a directory" do
    let(:argv) { ["/etc/hosts/editor", "file"] }

    it { expect { run.call }.to raise_error(Dot::Agent::UsageError, /cannot run/) }
  end

  describe "a NUL byte in the program" do
    let(:argv) { ["vi\0m", "file"] }

    it { expect { run.call }.to raise_error(Dot::Agent::UsageError, /cannot run/) }
  end

  describe "Ctrl-C while the program runs" do
    # The terminal sends SIGINT to the whole foreground group. The editor
    # owns it, and dota waits: it is neither interrupted nor ahead of it.
    let(:argv) { ["sh", "-c", "kill -INT $PPID; sleep 0.3; exit 0", "file"] }

    it { expect { run.call }.not_to raise_error }

    it "waits for the editor to finish" do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      run.call
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be >= 0.3
    end

    describe "with a handler already in place" do
      let(:handler) { proc {} }

      around do |example|
        original = Signal.trap("INT", handler)
        example.run
      ensure
        Signal.trap("INT", original)
      end

      it "puts it back" do
        run.call
        expect(Signal.trap("INT", handler)).to be(handler)
      end
    end
  end

  describe "TERM sent to dota while the program runs" do
    let(:argv) { ["sh", "-c", "kill -TERM $PPID; exec sleep 5", "file"] }

    it "passes it on, waits, and reports an interruption" do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      expect { run.call }.to raise_error(Dot::Agent::Interrupted)
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 4
    end

    it "puts the previous handler back" do
      before_handler = Signal.trap("TERM", "DEFAULT")
      expect { run.call }.to raise_error(Dot::Agent::Interrupted)
      expect(Signal.trap("TERM", before_handler)).to eq("DEFAULT")
    end
  end
end
