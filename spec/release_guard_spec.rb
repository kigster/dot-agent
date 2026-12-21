# frozen_string_literal: true

require "open3"
require "stringio"
require "tmpdir"

SCRIPT = File.expand_path("../bin/release-guard", __dir__)
load SCRIPT unless defined?(ReleaseGuard)

# `bin/release-guard` stands between a developer and an irreversible publish, so
# it is tested against real repositories: a bare `origin`, a checkout that pushes
# to it, and a second clone that plays whoever else publishes. Nothing here
# reaches a network or the developer's own remote, and git runs through
# HermeticGit.
RSpec.describe ReleaseGuard do
  let(:root) { Dir.mktmpdir("release-guard") }
  let(:origin) { File.join(root, "origin.git") }
  let(:work) { File.join(root, "work") }
  let(:other) { File.join(root, "other") }
  let(:version) { "1.0.0" }
  let(:git) { described_class::Git.new(repository: work, environment: HermeticGit::ENVIRONMENT) }
  let(:checks) { described_class::Checks.new(git:, version:) }

  after { FileUtils.remove_entry(root) }

  def run_git(dir, *) = HermeticGit.git(dir, *)

  # @return [Array<String>] the tags of the bare origin
  def remote_tags = run_git(origin, "tag", "--list").split

  # @return [Array<String>] the branches of the bare origin
  def remote_branches = run_git(origin, "for-each-ref", "--format=%(refname:short)", "refs/heads").split

  # A checkout on main with one commit, pushed to a bare origin.
  before do
    FileUtils.mkdir_p([origin, work])
    run_git(origin, "init", "-q", "--bare", "-b", "main")
    run_git(work, "init", "-q", "-b", "main")
    File.write(File.join(work, "README.md"), "dot-agent\n")
    HermeticGit.commit_all(work)
    run_git(work, "remote", "add", "origin", origin)
    run_git(work, "push", "-q", "-u", "origin", "main")
  end

  # Another clone of origin, for whoever else publishes.
  #
  # @return [void]
  def clone_other
    run_git(root, "clone", "-q", origin, other)
  end

  describe "a checkout that may release" do
    subject(:problems) { checks.problems }

    it { is_expected.to be_empty }
    it { expect(checks.results.size).to eq(7) }
  end

  describe "an unclean working tree" do
    subject(:problems) { checks.problems }

    context "with an edited tracked file" do
      before { File.write(File.join(work, "README.md"), "edited\n") }

      it { is_expected.to contain_exactly(a_string_matching(/uncommitted changes: README\.md/)) }
    end

    context "with a new file" do
      before { File.write(File.join(work, "notes.txt"), "x\n") }

      it { is_expected.to contain_exactly(a_string_matching(/uncommitted changes: notes\.txt/)) }
    end

    context "with many changed files" do
      before { 7.times { File.write(File.join(work, "f#{it}.txt"), "x\n") } }

      it { is_expected.to contain_exactly(a_string_matching(/and 2 more/)) }
    end
  end

  describe "the wrong branch" do
    subject(:problems) { checks.problems }

    context "with a topic branch checked out" do
      before { run_git(work, "checkout", "-q", "-b", "topic") }

      it { is_expected.to contain_exactly(a_string_matching(/on branch topic; releases are cut from main/)) }
    end

    context "with a detached HEAD" do
      before { run_git(work, "checkout", "-q", "--detach") }

      it { is_expected.to contain_exactly(a_string_matching(/HEAD is detached/)) }
    end
  end

  describe "a branch that is not origin/main" do
    subject(:problems) { checks.problems }

    context "when behind" do
      before do
        clone_other
        File.write(File.join(other, "more.txt"), "more\n")
        HermeticGit.commit_all(other, "more")
        run_git(other, "push", "-q", "origin", "main")
      end

      it { is_expected.to contain_exactly(a_string_matching(%r{is not origin/main .*: 0 ahead, 1 behind})) }
    end

    context "when ahead" do
      before do
        File.write(File.join(work, "local.txt"), "local\n")
        HermeticGit.commit_all(work, "local")
      end

      it { is_expected.to contain_exactly(a_string_matching(/1 ahead, 0 behind/)) }
    end
  end

  describe "a tag that exists" do
    subject(:problems) { checks.problems }

    context "with the tag local, on the very commit being released" do
      before { run_git(work, "tag", "v1.0.0") }

      it { is_expected.to contain_exactly(a_string_matching(/v1\.0\.0 already exists locally .*immutable/)) }
    end

    context "with the tag on the remote only" do
      before do
        clone_other
        run_git(other, "checkout", "-q", "-b", "side")
        File.write(File.join(other, "side.txt"), "side\n")
        HermeticGit.commit_all(other, "side")
        run_git(other, "tag", "v1.0.0")
        run_git(other, "push", "-q", "origin", "v1.0.0")
      end

      it { is_expected.to contain_exactly(a_string_matching(/v1\.0\.0 already exists on origin/)) }
    end

    context "with the tag on the remote, on the same commit" do
      before do
        run_git(work, "tag", "v1.0.0")
        run_git(work, "push", "-q", "origin", "v1.0.0")
        run_git(work, "tag", "-d", "v1.0.0")
      end

      it { is_expected.to include(a_string_matching(/v1\.0\.0 already exists on origin/)) }
    end
  end

  describe "a remote that cannot be reached" do
    subject(:problems) { checks.problems }

    before { run_git(work, "remote", "set-url", "origin", File.join(root, "nowhere.git")) }

    it { is_expected.to include(a_string_matching(/git fetch origin failed/)) }
    it { is_expected.to include(a_string_matching(/cannot read the tags of origin/)) }
  end

  describe "a version that is not MAJOR.MINOR.PATCH" do
    subject(:problems) { checks.problems }

    let(:version) { "1.0" }

    it { is_expected.to contain_exactly(a_string_matching(/"1\.0" is not MAJOR\.MINOR\.PATCH/)) }
  end

  describe "Tagger" do
    subject(:tagger) { described_class::Tagger.new(git:, checks:) }

    describe "#call when every check passes" do
      subject(:outcome) { tagger.call }

      it { is_expected.to be_empty }

      it "pushes the annotated tag, and nothing else" do
        outcome
        expect([remote_tags, remote_branches, run_git(origin, "cat-file", "-t", "refs/tags/v1.0.0").strip])
          .to eq([["v1.0.0"], ["main"], "tag"])
      end

      it "leaves the tag on the commit that was checked" do
        outcome
        expect(run_git(origin, "rev-parse", "v1.0.0^{commit}")).to eq(run_git(work, "rev-parse", "HEAD"))
      end
    end

    describe "#call with a dirty tree" do
      subject(:outcome) { tagger.call }

      before { File.write(File.join(work, "README.md"), "edited\n") }

      it { is_expected.not_to be_empty }

      it "creates and pushes nothing" do
        outcome
        expect([remote_tags, run_git(work, "tag", "--list").split]).to eq([[], []])
      end
    end

    describe "#call when the tag exists on the remote" do
      subject(:outcome) { tagger.call }

      let!(:published_at) do
        run_git(work, "tag", "v1.0.0")
        run_git(work, "push", "-q", "origin", "v1.0.0")
        run_git(work, "tag", "-d", "v1.0.0")
        run_git(origin, "rev-parse", "v1.0.0")
      end

      it { is_expected.to include(a_string_matching(/already exists on origin/)) }

      it "leaves the published tag untouched" do
        outcome
        expect(run_git(origin, "rev-parse", "v1.0.0")).to eq(published_at)
      end
    end

    describe "#call when the remote rejects the push" do
      subject(:outcome) { tagger.call }

      let(:hook) { File.join(origin, "hooks", "pre-receive") }

      before do
        File.write(hook, "#!/bin/sh\necho no >&2\nexit 1\n")
        File.chmod(0o755, hook)
      end

      it { is_expected.to contain_exactly(a_string_matching(/git push origin v1\.0\.0 failed/)) }

      it "removes the local tag so the command can run again" do
        outcome
        expect([remote_tags, run_git(work, "tag", "--list").split]).to eq([[], []])
      end
    end

    describe "#call when git cannot create the tag" do
      subject(:outcome) { tagger.call }

      before { run_git(work, "config", "tag.gpgSign", "true") }

      it { is_expected.to contain_exactly(a_string_matching(/git tag v1\.0\.0 failed/)) }
    end
  end

  describe "CLI" do
    subject(:status) { described_class::CLI.new(argv, stderr:, environment: HermeticGit::ENVIRONMENT).call }

    let(:stderr) { StringIO.new }
    let(:argv) { [command, version, "--repository", work] }
    let(:command) { "check" }

    context "when check passes" do
      it { is_expected.to eq(0) }

      it "lists every check as ok" do
        status
        expect(stderr.string.lines.count { it.start_with?("  ok") }).to eq(7)
      end
    end

    context "when check fails" do
      before { run_git(work, "checkout", "-q", "-b", "topic") }

      it { is_expected.to eq(1) }

      it "says why, and that nothing was done" do
        status
        expect(stderr.string).to include("REFUSED  on branch topic", "nothing was tagged or pushed")
      end
    end

    context "when tag succeeds" do
      let(:command) { "tag" }

      it { is_expected.to eq(0) }

      it "reports the tag" do
        status
        expect([stderr.string, remote_tags]).to match([include("created v1.0.0"), ["v1.0.0"]])
      end
    end

    context "when tag is refused" do
      let(:command) { "tag" }

      before { File.write(File.join(work, "README.md"), "edited\n") }

      it { is_expected.to eq(1) }

      it "pushes nothing" do
        status
        expect([stderr.string, remote_tags]).to match([include("refused; nothing was pushed"), []])
      end
    end

    context "with the remote and branch named" do
      let(:argv) { ["check", version, "--repository", work, "--remote", "origin", "--branch", "main"] }

      it { is_expected.to eq(0) }
    end

    context "without a command" do
      let(:argv) { [] }

      it { is_expected.to eq(64) }
    end

    context "with an unknown command" do
      let(:argv) { ["publish", version] }

      it { is_expected.to eq(64) }
    end

    context "with an unknown option" do
      let(:argv) { ["check", version, "--force"] }

      it { is_expected.to eq(64) }
    end

    context "with --help" do
      let(:argv) { ["--help"] }

      it { expect { status }.to raise_error(SystemExit) }
    end
  end

  describe "the script" do
    subject(:outcome) { Open3.capture3(HermeticGit::ENVIRONMENT, RbConfig.ruby, SCRIPT, "check", version, "--repository", work) }

    context "with a releasable checkout" do
      it { expect(outcome.last).to have_attributes(exitstatus: 0) }
    end

    context "with a dirty checkout" do
      before { File.write(File.join(work, "README.md"), "edited\n") }

      it { expect(outcome.last).to have_attributes(exitstatus: 1) }
      it { expect(outcome[1]).to include("REFUSED") }
    end
  end
end
