# frozen_string_literal: true

require "timeout"

RSpec.describe Dot::Agent::Sources::Runner do
  subject(:runner) { described_class.new(env: { "PATH" => "/usr/bin:/bin" }) }

  its(:path) { is_expected.to eq("/usr/bin:/bin") }

  it { expect(runner.capture("echo", "hi").first).to eq("hi\n") }
  it { expect(runner.capture("pwd", chdir: "/").first).to eq("/\n") }
  it { expect(runner.shell("exit 3").exitstatus).to eq(3) }
  it { expect(runner.shell("echo quiet", quiet: true)).to be_success }
  it { expect(runner.run("true")).to be(true) }

  # Given a plain command, Ruby looks for a program and starts no shell. macOS
  # has a program called `command`, Linux has not.
  describe "a shell builtin that is no program on PATH" do
    around do |example|
      path = ENV.fetch("PATH")
      ENV["PATH"] = "/bin"
      example.run
    ensure
      ENV["PATH"] = path
    end

    it { expect(runner.shell("command -v sh", quiet: true)).to be_success }
  end

  it { expect(runner.capture("/bin/sh", "-c", "echo $A; echo no >&2; exit 3", env: { "A" => "a" }, seconds: 20)).to match(["a\n", "no\n", have_attributes(exitstatus: 3)]) }
  it { expect { runner.capture("definitely-not-a-command", seconds: 5) }.to raise_error(Errno::ENOENT) }

  describe "a program that takes too long" do
    subject(:capture) { runner.capture("/bin/sh", "-c", "echo $$ > #{pid}; trap '' TERM; sleep 60 & wait; sleep 60", seconds: 0.5) }

    let(:pid) { File.join(Dir.mktmpdir("timed"), "pid") }

    after { FileUtils.rm_rf(File.dirname(pid)) }

    it "is stopped, with what it started" do
      expect { capture }.to raise_error(Errno::ETIMEDOUT)
      expect { Timeout.timeout(10) { sleep(0.05) while Process.kill(0, -File.read(pid).to_i) } }.to raise_error(SystemCallError)
    end
  end

  it { expect { runner.capture("definitely-not-a-command") }.to raise_error(Errno::ENOENT) }
end
