# frozen_string_literal: true

require "rbconfig"
require "timeout"
require_relative "../../../support/fake_gh"
require_relative "../checkout/profile_repository"

# The real executable, started as a process: a signal sent to dota alone
# cannot be tested from inside it. Each example ends by checking that nothing
# it started is still running.
RSpec.describe "dota generate NAME, signalled" do # rubocop:disable RSpec/DescribeClass
  include_context "with a fake gh"

  let(:exe) { File.expand_path("../../../../exe/dota", __dir__) }
  let(:stderr_file) { File.join(root, "dota.err") }
  let(:pid_file) { File.join(state, "create.pid") }
  let(:signals) { ["TERM"] }
  let(:arguments) { ["my-dot-agent-config"] }
  let(:hang_in_gh) { true }

  # @return [Integer] dota's pid, once the program it started is running under it
  let!(:dota) do
    FileUtils.touch(File.join(state, "create-hangs")) if hang_in_gh
    Process.spawn(world_environment, RbConfig.ruby, exe, "generate", "--flow", "minimal", *arguments, "-y",
                  in: File::NULL, out: File::NULL, err: stderr_file, pgroup: true)
  end
  let(:child_pid) { Timeout.timeout(20) { FakeGit.pid_from(pid_file) } }
  let(:status) { Timeout.timeout(20) { Process.wait2(dota).last } }
  let(:stderr) { File.read(stderr_file) }

  before do
    child_pid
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

  shared_examples "an interrupted publication" do
    it "exits 130, stops what it started, and says where the profile is", :aggregate_failures do
      expect(status.exitstatus).to eq(130)
      expect(stderr).to match(/dota: interrupted; the profile is committed in .*profile and may not be published\. To publish it, run `/)
      expect(FakeGit.alive?(child_pid)).to be(false)
      expect(FakeGit.survivors(root)).to be_empty
      expect(File.exist?(File.join(profile, ".git"))).to be(true)
    end
  end

  describe "while gh creates the repository" do
    %w[TERM INT HUP].each do |signal|
      describe "by #{signal}" do
        let(:signals) { [signal] }

        it_behaves_like "an interrupted publication"

        it { expect(stderr).to include("gh repo create alan-turing/my-dot-agent-config --private") }
      end
    end
  end

  # Only the push hangs: every other call, Bundler's `git ls-files -z`
  # included, goes to the real git, so nothing else can be left sleeping.
  describe "while git pushes to a remote" do
    let(:hang_in_gh) { false }
    let(:backup) { File.join(root, "backup.git") }
    let(:arguments) { ["my-dot-agent-config", backup] }
    let(:pid_file) { File.join(root, "push.pid") }
    let(:world_environment) do
      super().merge("PATH" => "#{LoggingGit.install(File.join(root, "logging-bin"), log: File.join(root, "git.log"),
                                                                                    hang_marker: File.join(root, "hang"), pid_file:)}" \
                              "#{File::PATH_SEPARATOR}#{super().fetch("PATH")}")
    end

    around do |example|
      FileUtils.mkdir_p(root)
      FileUtils.touch(File.join(root, "hang"))
      system(ProfileRepository::GIT, "init", "--quiet", "--bare", backup, exception: true)
      example.run
    end

    %w[TERM INT].each do |signal|
      describe "by #{signal}" do
        let(:signals) { [signal] }

        it_behaves_like "an interrupted publication"

        it { expect(stderr).to include("remote add origin #{backup}") }
      end
    end
  end
end
