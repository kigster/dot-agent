# frozen_string_literal: true

require "rbconfig"
require "timeout"
require_relative "../../../support/fake_gh"
require_relative "../checkout/profile_repository"

# The real executable, started as a process: a signal sent to dota alone
# cannot be tested from inside it.
RSpec.describe "dota generate NAME, signalled" do # rubocop:disable RSpec/DescribeClass
  include_context "with a fake gh"

  let(:exe) { File.expand_path("../../../../exe/dota", __dir__) }
  let(:stderr_file) { File.join(root, "dota.err") }
  let(:pid_file) { File.join(state, "create.pid") }
  let(:signals) { ["TERM"] }

  # @return [Integer] dota's pid, once gh is running under it
  let!(:dota) do
    FileUtils.touch(File.join(state, "create-hangs"))
    Process.spawn(world_environment, RbConfig.ruby, exe, "generate", "--flow", "minimal", "my-dot-agent-config", "-y",
                  in: File::NULL, out: File::NULL, err: stderr_file, pgroup: true)
  end
  let(:gh_pid) { Timeout.timeout(20) { FakeGit.pid_from(pid_file) } }
  let(:status) { Timeout.timeout(20) { Process.wait2(dota).last } }
  let(:stderr) { File.read(stderr_file) }

  before do
    gh_pid
    signals.each do |signal|
      Process.kill(signal, dota)
      sleep 0.3
    end
    status
  end

  after do
    Process.kill("KILL", dota)
  rescue Errno::ESRCH
    nil
  end

  shared_examples "an interrupted publication" do
    it "exits 130, stops gh, and says where the profile is", :aggregate_failures do
      expect(status.exitstatus).to eq(130)
      expect(stderr).to match(%r{dota: interrupted; the profile is committed in .*profile and may not be published\. To publish it: gh repo create alan-turing/my-dot-agent-config})
      expect(FakeGit.alive?(gh_pid)).to be(false)
      expect(File.exist?(File.join(profile, ".git"))).to be(true)
    end
  end

  %w[TERM INT HUP].each do |signal|
    describe "by #{signal}" do
      let(:signals) { [signal] }

      it_behaves_like "an interrupted publication"
    end
  end
end
