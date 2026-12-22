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
  let(:changelog) { "## [Unreleased]\n\n## [1.0.0] - 2026-12-20\n" }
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
    File.write(File.join(work, "CHANGELOG.md"), changelog)
    HermeticGit.commit_all(work)
    run_git(work, "remote", "add", "origin", origin)
    run_git(work, "push", "-q", "-u", "origin", "main")
  end

  # @param name [String] a hook of the bare origin
  # @param body [String] shell commands
  # @return [void]
  def write_hook(name, body)
    hook = File.join(origin, "hooks", name)
    File.write(hook, "#!/bin/sh\n#{body}")
    File.chmod(0o755, hook)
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
    it { expect(checks.results.size).to eq(9) }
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

  describe "a changelog without the version" do
    subject(:problems) { checks.problems }

    {
      "only unreleased changes" => "## [Unreleased]\n\n- Fix 1.0.0\n",
      "a version that starts the same" => "## [1.0.01]\n\n## [1.0.0.pre]\n",
      "a version its dots would match" => "## [1x0x0] - 2026-12-20\n",
      "the version in the text only" => "## [Unreleased]\n\nSee ## [1.0.0] - 2026-12-20\n"
    }.each do |what, text|
      context "with #{what}" do
        let(:changelog) { text }

        it { is_expected.to contain_exactly(a_string_matching(/CHANGELOG\.md has no heading for 1\.0\.0: rename \[Unreleased\]/)) }
      end
    end

    context "with no changelog at all" do
      before do
        run_git(work, "rm", "-q", "CHANGELOG.md")
        HermeticGit.commit_all(work)
        run_git(work, "push", "-q", "origin", "main")
      end

      it { is_expected.to contain_exactly("HEAD has no CHANGELOG.md") }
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
    let(:changelog) { "## [1.0]\n" }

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

    # A pre-receive hook that rejects the push of the release tag, and lets anything else through.
    #
    # @param before_rejecting [String] shell commands to run first
    # @return [String]
    def reject_the_tag(before_rejecting = "")
      "grep -q refs/tags/v1.0.0 || exit 0\n#{before_rejecting}\necho no >&2\nexit 1\n"
    end

    # @param sha [String]
    # @return [String] a shell command that makes origin hold the tag at that commit, from inside a hook
    def publish_at(sha)
      "/usr/bin/env -u GIT_QUARANTINE_PATH -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES " \
        "git --git-dir=#{origin} update-ref refs/tags/v1.0.0 #{sha}"
    end

    describe "#call when the remote rejects the push" do
      subject(:outcome) { tagger.call }

      before { write_hook("pre-receive", reject_the_tag) }

      it { is_expected.to include(a_string_matching(/git push of v1\.0\.0 to origin failed/), "the local tag v1.0.0 was removed") }

      it "removes the local tag so the command can run again" do
        outcome
        expect([remote_tags, run_git(work, "tag", "--list").split]).to eq([[], []])
      end
    end

    describe "#call when the remote rejects the push and then becomes unreachable" do
      subject(:outcome) { tagger.call }

      before { write_hook("pre-receive", reject_the_tag("mv #{origin} #{origin}.moved")) }

      it { is_expected.to contain_exactly(a_string_matching(/whether origin has the tag is unknown, so the local tag is kept/)) }

      it "keeps the local tag" do
        outcome
        expect(run_git(work, "tag", "--list").split).to eq(["v1.0.0"])
      end
    end

    describe "#call when the remote rejects the push but holds the tag at the same commit" do
      subject(:outcome) { tagger.call }

      before { write_hook("pre-receive", reject_the_tag(publish_at(run_git(work, "rev-parse", "HEAD").strip))) }

      it { is_expected.to contain_exactly(a_string_matching(/at the same commit all the same, so the local tag is kept/)) }
    end

    describe "#call when someone published the tag first, at another commit" do
      subject(:outcome) { tagger.call }

      let!(:first_commit) { run_git(work, "rev-parse", "HEAD").strip }

      before do
        File.write(File.join(work, "second.txt"), "second\n")
        HermeticGit.commit_all(work, "second")
        run_git(work, "push", "-q", "origin", "main")
        write_hook("pre-receive", reject_the_tag(publish_at(first_commit)))
      end

      it { is_expected.to include(a_string_matching(/has v1\.0\.0 at \h{7}, not \h{7}: someone published first/), "the local tag v1.0.0 was removed") }

      it "leaves the remote's tag where it was" do
        outcome
        expect(run_git(origin, "rev-parse", "v1.0.0^{commit}").strip).to eq(first_commit)
      end
    end

    describe "#call when the remote gains a tag of its own during the push" do
      subject(:outcome) { tagger.call }

      before { write_hook("post-receive", "git --git-dir=#{origin} update-ref refs/tags/stray HEAD\n") }

      it { is_expected.to contain_exactly(a_string_matching(%r{UNEXPECTED: besides v1\.0\.0, origin changed during the push: refs/tags/stray})) }
    end

    describe "#call when the remote gains a branch during the push" do
      subject(:outcome) { tagger.call }

      before { write_hook("post-receive", "git --git-dir=#{origin} update-ref refs/heads/stray HEAD\n") }

      it { is_expected.to contain_exactly(a_string_matching(%r{UNEXPECTED: besides v1\.0\.0, origin changed during the push: refs/heads/stray})) }
    end

    describe "#remote_state when every check passes" do
      subject(:remote_state) { tagger.tap(&:call).remote_state }

      it { is_expected.to eq(:present) }
    end

    describe "#remote_state when a check fails" do
      subject(:remote_state) { tagger.tap(&:call).remote_state }

      before { File.write(File.join(work, "README.md"), "edited\n") }

      it { is_expected.to eq(:untouched) }
    end

    describe "#remote_state when the remote rejects the push" do
      subject(:remote_state) { tagger.tap(&:call).remote_state }

      before { write_hook("pre-receive", reject_the_tag) }

      it { is_expected.to eq(:absent) }
    end

    describe "#remote_state when the remote rejects the push and then becomes unreachable" do
      subject(:remote_state) { tagger.tap(&:call).remote_state }

      before { write_hook("pre-receive", reject_the_tag("mv #{origin} #{origin}.moved")) }

      it { is_expected.to eq(:unknown) }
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
        expect(stderr.string.lines.count { it.start_with?("  ok") }).to eq(9)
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

      it "reports the tag, and that nothing else on the remote changed" do
        status
        expect([stderr.string, remote_tags]).to match([include("created v1.0.0, pushed it to origin and verified that no other tag or branch of origin changed"), ["v1.0.0"]])
      end
    end

    context "when tag is refused" do
      let(:command) { "tag" }

      before { File.write(File.join(work, "README.md"), "edited\n") }

      it { is_expected.to eq(1) }

      it "pushes nothing" do
        status
        expect([stderr.string, remote_tags]).to match([include("refused; nothing was tagged or pushed"), []])
      end
    end

    context "when the remote rejects the pushed tag" do
      let(:command) { "tag" }

      before { write_hook("pre-receive", "echo no >&2\nexit 1\n") }

      it { is_expected.to eq(1) }

      it "says origin does not hold the tag, and that the local one is gone" do
        status
        expect(stderr.string).to include("STOPPED  git push of v1.0.0 to origin failed", "STOPPED  the local tag v1.0.0 was removed",
                                         "release-guard: stopped; origin does not hold v1.0.0, so nothing was published")
      end

      it "does not claim that nothing was tagged" do
        status
        expect(stderr.string).not_to include("nothing was tagged or pushed")
      end
    end

    context "when the remote rejects the pushed tag and then cannot be read" do
      let(:command) { "tag" }

      before { write_hook("pre-receive", "mv #{origin} #{origin}.moved\necho no >&2\nexit 1\n") }

      it { is_expected.to eq(1) }

      it "says the outcome is unknown, and how to look" do
        status
        expect(stderr.string).to include("release-guard: stopped; whether origin holds v1.0.0 is unknown. " \
                                         "Look before running again: git ls-remote --tags origin refs/tags/v1.0.0")
      end
    end

    context "when the tag arrives but the remote changes beyond it" do
      let(:command) { "tag" }

      before { write_hook("post-receive", "git --git-dir=#{origin} update-ref refs/heads/stray HEAD\n") }

      it { is_expected.to eq(1) }

      it "says the tag is on origin, and to read the problem first" do
        status
        expect(stderr.string).to include("release-guard: stopped with v1.0.0 on origin; read the lines above before going on")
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

  # The guard runs in production with the developer's own global git
  # configuration. HermeticGit pins it away for seeding, so these examples hand the
  # guard a hostile one on purpose.
  describe "a hostile global git configuration" do
    subject(:status) { described_class::CLI.new(["tag", version, "--repository", work], stderr:, environment: hostile).call }

    let(:stderr) { StringIO.new }
    let(:hostile_file) { File.join(root, "hostile.gitconfig") }
    let(:hostile) { HermeticGit::ENVIRONMENT.merge("GIT_CONFIG_GLOBAL" => hostile_file) }
    let(:other_origin) { File.join(root, "elsewhere.git") }
    let(:config) { "" }

    # @return [Array<String>] every ref of the bare origin, tags and branches
    def remote_refs = run_git(origin, "for-each-ref", "--format=%(refname)").split

    before { File.write(hostile_file, config) }

    context "with push.followTags, and an annotated tag nobody meant to publish" do
      let(:config) { "[push]\n\tfollowTags = true\n" }

      before { run_git(work, "tag", "-a", "internal-note", "-m", "private") }

      it { is_expected.to eq(0) }

      it "pushes the release tag and no other" do
        status
        expect(remote_refs).to contain_exactly("refs/heads/main", "refs/tags/v1.0.0")
      end
    end

    context "with push.default=matching and a pushDefault elsewhere" do
      let(:config) { "[push]\n\tdefault = matching\n[remote]\n\tpushDefault = elsewhere\n" }

      before do
        run_git(root, "init", "-q", "--bare", other_origin)
        run_git(work, "remote", "add", "elsewhere", other_origin)
        run_git(work, "branch", "side")
      end

      it "pushes the one tag to origin, and nothing anywhere else" do
        status
        expect([remote_refs, run_git(other_origin, "for-each-ref").split]).to eq([%w[refs/heads/main refs/tags/v1.0.0], []])
      end
    end

    context "with a pushurl for origin" do
      let(:config) { "[remote \"origin\"]\n\tpushurl = #{other_origin}\n" }

      before { run_git(root, "init", "-q", "--bare", other_origin) }

      it { is_expected.to eq(1) }

      it "refuses, names both addresses, and pushes nothing" do
        status
        expect([stderr.string, remote_tags, run_git(other_origin, "tag", "--list").split])
          .to match([include("pushes to #{other_origin}", "reads #{origin}"), [], []])
      end
    end

    context "with a pushInsteadOf rewrite" do
      let(:config) { "[url \"#{other_origin}\"]\n\tpushInsteadOf = #{origin}\n" }

      before { run_git(root, "init", "-q", "--bare", other_origin) }

      it { is_expected.to eq(1) }
    end

    context "with a push refspec for origin that sends every tag and branch" do
      let(:config) { "[remote \"origin\"]\n\tpush = +refs/tags/*:refs/tags/*\n\tpush = +refs/heads/*:refs/heads/*\n" }

      before do
        run_git(work, "tag", "-a", "internal-note", "-m", "private")
        run_git(work, "branch", "side")
      end

      it { is_expected.to eq(0) }

      it "pushes the release tag and nothing else" do
        status
        expect(remote_refs).to contain_exactly("refs/heads/main", "refs/tags/v1.0.0")
      end
    end

    context "with tag signing on and a gpg that always fails" do
      let(:config) { "[tag]\n\tgpgsign = true\n[gpg]\n\tprogram = /usr/bin/false\n" }

      it { is_expected.to eq(1) }

      it "creates and pushes nothing" do
        status
        expect([remote_tags, run_git(work, "tag", "--list").split]).to eq([[], []])
      end
    end

    context "with a core.hooksPath whose pre-push hook always fails" do
      let(:hooks) { File.join(root, "hooks") }
      let(:config) { "[core]\n\thooksPath = #{hooks}\n" }

      before do
        FileUtils.mkdir_p(hooks)
        File.write(File.join(hooks, "pre-push"), "#!/bin/sh\nexit 1\n")
        File.chmod(0o755, File.join(hooks, "pre-push"))
      end

      it { is_expected.to eq(0) }

      it "still pushes the tag, which the checks have already vouched for" do
        status
        expect(remote_tags).to eq(["v1.0.0"])
      end
    end

    context "with a local branch that has the tag's name" do
      before { run_git(work, "branch", "v1.0.0") }

      it { is_expected.to eq(0) }

      it "pushes the tag, not the branch" do
        status
        expect([remote_tags, remote_branches]).to eq([["v1.0.0"], ["main"]])
      end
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
