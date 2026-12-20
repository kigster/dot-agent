# frozen_string_literal: true

require "tmpdir"
require_relative "../checkout/profile_repository"

RSpec.describe Dot::Agent::Publish::Command do
  subject(:result) { described_class.new(grace: 0.3).call(*argv) }

  let(:root) { Dir.mktmpdir("dot-agent-command") }
  let(:pid_file) { File.join(root, "program.pid") }
  let(:bin) { File.join(root, "bin") }
  let(:script) { "echo out; echo err >&2; exit 3" }
  let(:argv) { ["program"] }

  around do |example|
    FileUtils.mkdir_p(bin)
    File.write(File.join(bin, "program"), "#!/bin/sh\n#{script}\n")
    File.chmod(0o755, File.join(bin, "program"))
    saved = ENV.fetch("PATH")
    ENV["PATH"] = "#{bin}#{File::PATH_SEPARATOR}#{saved}"
    example.run
  ensure
    ENV["PATH"] = saved
    FileUtils.rm_rf(root)
  end

  describe "when the program fails" do
    its(:out) { is_expected.to eq("out\n") }
    its(:err) { is_expected.to eq("err\n") }
    it { is_expected.not_to be_success }
    its("status.exitstatus") { is_expected.to eq(3) }
  end

  describe "when the argument looks like shell" do
    let(:script) { "printf '%s' \"$1\"" }
    let(:argv) { ["program", "$(touch #{File.join(root, "pwned")}); echo x"] }

    its(:out) { is_expected.to start_with("$(touch") }

    it("runs no shell") do
      result
      expect(File.exist?(File.join(root, "pwned"))).to be(false)
    end
  end

  describe "when the program is not installed" do
    let(:argv) { ["no-such-program-anywhere"] }

    it { expect { result }.to raise_error(Dot::Agent::Publish::Missing, /no-such-program-anywhere is not on PATH/) }
  end

  describe "when the program cannot be started with this argument" do
    let(:argv) { ["program", "x" * 5_000_000] }

    it { expect { result }.to raise_error(Dot::Agent::ConfigError, /cannot run program: /) }
  end

  describe "when dota is signalled while the program runs" do
    let(:script) { "echo $$ > #{pid_file}\nexec sleep 30" }

    def signal_when_running
      Thread.new do
        sleep 0.02 until File.exist?(pid_file) && !File.empty?(pid_file)
        Thread.main.raise(SignalException, "TERM")
      end
    end

    it "stops the program, and passes the signal on" do
      signal_when_running
      expect { result }.to raise_error(SignalException)
      expect(FakeGit.alive?(Integer(File.read(pid_file)))).to be(false)
    end

    describe "and the program ignores TERM" do
      let(:script) { "trap '' TERM\necho $$ > #{pid_file}\nwhile :; do sleep 0.1; done" }

      it "kills it after the grace period" do
        signal_when_running
        expect { result }.to raise_error(SignalException)
        expect(FakeGit.alive?(Integer(File.read(pid_file)))).to be(false)
      end
    end

    describe "and the program has already gone" do
      subject(:stopping) { described_class.new(grace: 0.3).send(:stop, gone) }

      let(:gone) { Process.spawn("true").tap { Process.wait(it) } }

      it { is_expected.to be_nil }
    end
  end
end
