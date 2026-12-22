# frozen_string_literal: true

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

  it { expect { runner.capture("definitely-not-a-command") }.to raise_error(Errno::ENOENT) }
end
