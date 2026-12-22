# frozen_string_literal: true

require "rbconfig"
require "timeout"
require_relative "../../checkout/profile_repository"

# The one place the real executable is started as a process: a signal sent to
# dota alone cannot be tested from inside it.
RSpec.describe "dota local clone, signalled" do # rubocop:disable RSpec/DescribeClass
  include_context "with a hermetic git"

  let(:exe) { File.expand_path("../../../../../exe/dota", __dir__) }
  let(:profile) { File.join(root, "profile") }
  let(:stderr_file) { File.join(root, "dota.err") }
  let(:signals) { ["TERM"] }
  let(:fake_git) { "echo $$ > #{pid_file}\nexec sleep 30" }
  let(:dota_environment) do
    ProfileRepository::ENVIRONMENT.merge("HOME" => root, "XDG_CONFIG_HOME" => File.join(root, "config"), "PATH" => search_path)
  end

  # @return [Integer] dota's pid, once git is running under it
  let!(:dota) do
    Process.spawn(dota_environment, RbConfig.ruby, exe, "local", "clone", "--profile", profile, ProfileRepository.shared,
                  in: File::NULL, out: File::NULL, err: stderr_file, pgroup: true)
  end
  let(:git_pid) { Timeout.timeout(20) { FakeGit.pid_from(pid_file) } }
  let(:status) { Timeout.timeout(20) { Process.wait2(dota).last } }
  let(:stderr) { File.read(stderr_file) }

  before do
    git_pid
    signals.each do |signal|
      Process.kill(signal, dota)
      sleep 0.3
    end
    status
  end

  after do
    Process.kill("KILL", dota)
    Process.wait(dota)
  rescue Errno::ESRCH, Errno::ECHILD
    nil
  end

  # One process per signal, and every claim checked on it: starting dota costs a second.
  shared_examples "an interrupted clone" do
    it "exits 130 with a message, stops git, and leaves nothing behind", :aggregate_failures do
      expect(status.exitstatus).to eq(130)
      expect(stderr).to match(/\Adota: interrupted; nothing was written to #{Regexp.escape(profile)}\n\z/)
      expect(FakeGit.alive?(git_pid)).to be(false)
      expect(FakeGit.survivors(root)).to be_empty
      expect(Dir.children(root)).to contain_exactly("fake-bin", "git.pid", "dota.err")
    end
  end

  %w[TERM INT HUP].each do |signal|
    describe "by #{signal}" do
      let(:signals) { [signal] }

      it_behaves_like "an interrupted clone"
    end
  end

  describe "by TERM, then INT while git ignores TERM" do
    let(:signals) { %w[TERM INT] }
    let(:fake_git) { "trap '' TERM\necho $$ > #{pid_file}\nwhile :; do sleep 0.1; done" }

    it_behaves_like "an interrupted clone"
  end
end
