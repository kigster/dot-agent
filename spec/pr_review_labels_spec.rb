# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "rspec/its"
require "shellwords"
require "tmpdir"

# What one run of the script left behind.
PrReviewLabelsRun = Struct.new(:out, :err, :code)

# Every label the script knows, for a repository that already has them all.
LABEL_NAMES = %w[review-in-progress review-approved review-passed review-rejected
                 review-opsec-ok review-opsec-issue low-risk-ai-mergeable human-should-merge-this
                 review-addressed conflicts-resolved completed merged].freeze

# An issue in the same repository as the pull request the examples use.
ISSUE_URL = "https://github.com/acme/widgets/issues/7"

# `exe/pr-review-labels` is a standalone executable, so it is tested the way
# it is used: run as a process, against a fake `gh` first on PATH. The fake keeps
# the repository's and the pull request's labels in a JSON file, applies the
# label commands to them, and records every call, so each example can read back
# what the script did. Nothing here reaches GitHub.
RSpec.describe "exe/pr-review-labels" do
  subject(:result) { invoke(*argv) }

  let(:script) { File.expand_path("../exe/pr-review-labels", __dir__) }
  let(:url) { "https://github.com/acme/widgets/pull/7" }
  let(:repo_labels) { [] }
  let(:pr_labels) { [] }
  let(:gh_fails) { false }
  let(:gh_garbage) { false }
  let(:edits) { state["calls"].count { |c| c["args"][1] == "edit" } }
  let(:ruby) { RbConfig.ruby }
  let(:extra_env) { {} }
  let(:tmp) { Dir.mktmpdir("pr-review-labels") }
  let(:state_path) { File.join(tmp, "state.json") }
  let(:state) { JSON.parse(File.read(state_path)) }
  let(:labels_after) { state["pr"] }
  let(:created) { state["calls"].select { |c| c["args"].first(2) == %w[label create] }.map { |c| c["args"] } }

  # A fake gh that understands the commands the script runs. The labels in
  # state["pr"] stand for the issue's when it is asked about an issue.
  let(:fake_gh) do
    <<~RUBY
      #!#{RbConfig.ruby}
      require "json"
      path = ENV.fetch("FAKE_GH_STATE")
      state = JSON.parse(File.read(path))
      state["calls"] << {"args" => ARGV, "gh_token" => ENV.key?("GH_TOKEN")}
      File.write(path, JSON.dump(state))
      if state["fail"]
        $stderr.puts "HTTP 401: Bad credentials"
        exit 1
      end
      if state["garbage"]
        puts "<html>rate limited</html>"
        exit 0
      end
      case ARGV.first(2)
      when %w[label list] then puts JSON.dump(state["repo"].map { |n| {"name" => n} })
      when %w[pr view], %w[issue view] then puts JSON.dump("labels" => state["pr"].map { |n| {"name" => n} })
      when %w[label create] then state["repo"] << ARGV[2]
      when %w[pr edit], %w[issue edit]
        ARGV.each_cons(2) do |flag, value|
          state["pr"] << value if flag == "--add-label"
          state["pr"].delete(value) if flag == "--remove-label"
        end
      else
        $stderr.puts "fake gh: unexpected \#{ARGV.inspect}"
        exit 3
      end
      File.write(path, JSON.dump(state))
    RUBY
  end

  before do
    FileUtils.mkdir_p(File.join(tmp, "bin"))
    File.write(File.join(tmp, "bin", "gh"), fake_gh)
    File.chmod(0o755, File.join(tmp, "bin", "gh"))
    File.write(state_path, JSON.dump("repo" => repo_labels, "pr" => pr_labels, "calls" => [], "fail" => gh_fails,
                                     "garbage" => gh_garbage))
  end

  after { FileUtils.rm_rf(tmp) }

  # Bundler's variables are cleared: the script never runs under `bundle exec`,
  # and RUBYOPT=-rbundler/setup would break /usr/bin/ruby outright.
  #
  # @param args [Array<String>] the script's arguments
  # @return [PrReviewLabelsRun]
  def invoke(*)
    unbundled = %w[RUBYOPT RUBYLIB BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION GEM_HOME GEM_PATH]
                .map { |name| [name, nil] }.to_h
    env = unbundled.merge("PATH" => "#{tmp}/bin:#{ENV.fetch("PATH")}", "FAKE_GH_STATE" => state_path).merge(extra_env)
    out, err, status = Open3.capture3(env, ruby, script, *)
    PrReviewLabelsRun.new(out: out, err: err, code: status.exitstatus)
  end

  context "when a review starts on a pull request in a repository without the label" do
    let(:argv) { [url, "start"] }

    before { result }

    it "creates the label with its colour and description", :aggregate_failures do
      expect(result.code).to eq(0)
      expect(result.out).to eq("review-in-progress\n")
      expect(created).to eq([["label", "create", "review-in-progress", "--repo", "acme/widgets", "--color", "FFBE20",
                              "--description", "A reviewer has started and has not reached a verdict yet"]])
      expect(labels_after).to eq(["review-in-progress"])
    end
  end

  context "when the verdict replaces the review in progress" do
    let(:argv) { [url, "verdict", "passed"] }
    let(:repo_labels) { ["review-in-progress", "review-passed", "ready for merge", "needs-docs", "review-opsec-ok"] }
    let(:pr_labels) { ["review-in-progress", "ready for merge", "needs-docs", "review-opsec-ok"] }

    before { result }

    it "swaps in the verdict and clears the old ready-for-merge label", :aggregate_failures do
      expect(result.code).to eq(0)
      expect(labels_after).to contain_exactly("review-passed", "needs-docs", "review-opsec-ok")
      # creates no label the repository already has
      expect(created).to be_empty
    end
  end

  context "when the security pass finds a hole" do
    let(:argv) { [url, "opsec", "issue"] }
    let(:repo_labels) { ["review-opsec-ok", "review-approved"] }
    let(:pr_labels) { ["review-opsec-ok", "review-approved"] }

    before { result }

    it "replaces the opsec label and leaves the verdict alone", :aggregate_failures do
      expect(labels_after).to contain_exactly("review-opsec-issue", "review-approved")
      expect(created.map { |args| args[2] }).to eq(["review-opsec-issue"])
    end
  end

  context "when the risk call says a human should merge" do
    let(:argv) { [url, "risk", "human"] }
    let(:pr_labels) { ["low-risk-ai-mergeable", "review-rejected"] }
    let(:repo_labels) { pr_labels }

    before { result }

    it { expect(labels_after).to contain_exactly("human-should-merge-this", "review-rejected") }
  end

  # Another reviewer's block must survive a second review: the rule that a
  # rejected pull request never merges depends on it.
  context "when another review already rejected the pull request" do
    let(:pr_labels) { ["review-rejected", "review-opsec-issue"] }
    let(:repo_labels) { LABEL_NAMES }

    before { result }

    context "and a second review starts" do
      let(:argv) { [url, "start"] }

      it "keeps the block beside it", :aggregate_failures do
        expect(result.code).to eq(0)
        expect(labels_after).to contain_exactly("review-in-progress", "review-rejected", "review-opsec-issue")
      end
    end

    context "and the second review passes it" do
      let(:argv) { [url, "verdict", "passed"] }

      it "changes no label", :aggregate_failures do
        expect(result.code).to eq(3)
        expect(result.err).to include("review-rejected is on the pull request", "--clear-blocking")
        expect([edits, labels_after]).to eq([0, pr_labels])
      end
    end

    context "and the security pass now finds nothing" do
      let(:argv) { [url, "opsec", "ok"] }

      its(:code) { is_expected.to eq(3) }
      its(:err) { is_expected.to include("review-opsec-issue is on the pull request") }
    end

    context "and the reviewer who rejected it lifts the block with --clear-blocking" do
      let(:argv) { ["--clear-blocking", url, "verdict", "passed"] }

      it "exits 0, checks the labels after", :aggregate_failures do
        expect(result.code).to eq(0)
        expect(labels_after).to contain_exactly("review-passed", "review-opsec-issue")
      end
    end
  end

  context "when the block on the pull request is spelled Review-Rejected" do
    let(:pr_labels) { ["Review-Rejected"] }
    let(:repo_labels) { ["Review-Rejected"] }

    before { result }

    context "and a second review starts" do
      let(:argv) { [url, "start"] }

      it("keeps the block beside it") { expect(labels_after).to eq(%w[Review-Rejected review-in-progress]) }
    end

    context "and a second review passes it" do
      let(:argv) { [url, "verdict", "passed"] }

      its(:code) { is_expected.to eq(3) }
      it("changes no label") { expect([edits, labels_after]).to eq([0, pr_labels]) }
    end

    context "and the reviewer lifts it with --clear-blocking" do
      let(:argv) { ["--clear-blocking", url, "verdict", "passed"] }

      it("takes it off by its own spelling") { expect(labels_after).to eq(["review-passed"]) }
    end
  end

  context "when a rejection replaces the old do-not-merge label" do
    let(:argv) { [url, "verdict", "rejected"] }
    let(:pr_labels) { ["do not merge"] }
    let(:repo_labels) { LABEL_NAMES }

    before { result }

    it "needs no flag, since the pull request stays blocked", :aggregate_failures do
      expect(result.code).to eq(0)
      expect(labels_after).to eq(["review-rejected"])
    end
  end

  context "with --dry-run" do
    let(:argv) { ["-n", url, "verdict", "rejected"] }
    let(:pr_labels) { ["review-in-progress"] }

    before { result }

    its(:code) { is_expected.to eq(0) }

    it "prints the commands that would change labels, each one ready to paste into a shell" do
      expect(result.out.lines.map { |line| Shellwords.split(line) }).to eq([
                                                                             ["gh", "label", "create", "review-rejected", "--repo", "acme/widgets", "--color", "b60205",
                                                                              "--description", "The review has an open 🔴, 🛑 or 🚫"],
                                                                             %w[gh pr edit 7 --repo acme/widgets --add-label review-rejected --remove-label review-in-progress]
                                                                           ])
    end

    it "changes nothing" do
      expect([labels_after, state["repo"]]).to eq([["review-in-progress"], []])
    end
  end

  context "with show" do
    let(:argv) { [url, "show"] }
    let(:pr_labels) { ["review-approved", "needs-docs"] }

    its(:code) { is_expected.to eq(0) }
    its(:out) { is_expected.to eq("review-approved\nneeds-docs\n") }
  end

  context "with --help" do
    let(:argv) { ["--help"] }

    its(:code) { is_expected.to eq(0) }
    its(:out) { is_expected.to include("Usage: pr-review-labels [-n] <pr-url> start") }
  end

  context "with a URL that is neither a pull request nor an issue" do
    let(:argv) { ["https://github.com/acme/widgets", "complete"] }

    its(:code) { is_expected.to eq(2) }
    its(:err) { is_expected.to include("not a pull request or issue URL", "Usage:") }
  end

  [%w[start], %w[verdict passed], %w[opsec ok], %w[risk low]].each do |command|
    context "with #{command.join(" ")} on an issue" do
      let(:argv) { [ISSUE_URL, *command] }

      before { result }

      its(:code) { is_expected.to eq(2) }
      its(:err) { is_expected.to include("#{command.first} needs a pull request", "Usage:") }
      it("fails before calling gh") { expect(state["calls"]).to be_empty }
    end
  end

  context "when a pull request is complete" do
    let(:argv) { [url, "complete"] }
    let(:pr_labels) { %w[review-in-progress review-rejected low-risk-ai-mergeable needs-docs] }

    before { result }

    its(:code) { is_expected.to eq(0) }

    it "creates the label bright green" do
      expect(created).to eq([["label", "create", "completed", "--repo", "acme/widgets", "--color", "00FF00",
                              "--description", "Built, and ready for review"]])
    end

    it("takes no other label off") { expect(labels_after).to match_array(pr_labels + ["completed"]) }
  end

  [[], ["--clear-blocking"]].each do |flags|
    context "when a pull request with every other label is complete #{flags.join}".strip do
      let(:argv) { [*flags, url, "complete"] }
      let(:repo_labels) { LABEL_NAMES }
      let(:pr_labels) { LABEL_NAMES - ["completed"] }

      before { result }

      it("keeps them all") { expect(labels_after).to match_array(LABEL_NAMES) }
    end
  end

  context "when the repository spells the label Completed" do
    let(:argv) { [url, "complete"] }
    let(:repo_labels) { ["Completed"] }

    before { result }

    its(:code) { is_expected.to eq(0) }
    it("uses it, since GitHub ignores case") { expect(created).to be_empty }
  end

  # completed says that the change is ready for review, or past it.
  {
    %w[start] => [%w[completed review-addressed], %w[completed review-in-progress]],
    %w[verdict passed] => [%w[completed review-in-progress], %w[completed review-passed]],
    %w[verdict rejected] => [%w[Completed review-in-progress bug], %w[bug review-rejected]],
    %w[addressed] => [%w[bug review-rejected], %w[bug review-rejected review-addressed completed]]
  }.each do |command, (before, after)|
    context "with #{command.join(" ")} on a pull request that has #{before.join(", ")}" do
      let(:argv) { [url, *command] }
      let(:pr_labels) { before }

      before { result }

      it("leaves #{after.join(", ")}") { expect([result.code, labels_after]).to eq([0, after]) }
    end
  end

  context "when a rejection is answered in a repository without the labels" do
    let(:argv) { [url, "addressed"] }

    before { result }

    it("creates both") { expect(created.map { |args| args.values_at(2, 6) }).to eq([%w[review-addressed A2FF02], %w[completed 00FF00]]) }
  end

  { "a pull request" => "https://github.com/acme/widgets/pull/7", "an issue" => ISSUE_URL }.each do |subject, subject_url|
    context "when #{subject} is merged" do
      let(:argv) { [subject_url, "merged"] }
      let(:pr_labels) { %w[completed review-approved low-risk-ai-mergeable] }

      before { result }

      it "adds the purple of GitHub, and takes nothing off", :aggregate_failures do
        expect(created).to eq([["label", "create", "merged", "--repo", "acme/widgets", "--color", "8250df",
                                "--description", "Merged, and verified on the default branch"]])
        expect(labels_after).to match_array(pr_labels + ["merged"])
      end
    end
  end

  context "when an issue is complete" do
    let(:argv) { [ISSUE_URL, "complete"] }
    let(:repo_labels) { ["completed"] }
    let(:pr_labels) { ["bug"] }

    before { result }

    its(:code) { is_expected.to eq(0) }
    its(:out) { is_expected.to eq("bug, completed\n") }

    it "reads and edits the issue, not a pull request" do
      view = "issue view 7 --repo acme/widgets --json labels"
      expect(state["calls"].map { |c| c["args"].join(" ") })
        .to eq([view, "label list --repo acme/widgets --limit 1000 --json name",
                "issue edit 7 --repo acme/widgets --add-label completed", view])
    end
  end

  context "when an issue with a longer number is complete, in a repository with a label that only starts alike" do
    let(:argv) { ["https://github.com/acme/widgets/issues/110#issuecomment-1", "complete"] }
    let(:repo_labels) { ["completed-by-bot"] }

    before { result }

    it("names that issue") { expect(state["calls"].map { |c| c["args"] }).to include(start_with("issue", "edit", "110")) }
    it("creates the label") { expect(created.map { |args| args[2] }).to eq(["completed"]) }
  end

  context "when an issue is complete in a repository without the label" do
    let(:argv) { [ISSUE_URL, "complete"] }

    before { result }

    it("creates it there") { expect(created.map { |args| args[2, 3] }).to eq([%w[completed --repo acme/widgets]]) }
    it { expect(labels_after).to eq(["completed"]) }
  end

  context "when an issue is complete, with --dry-run" do
    let(:argv) { ["-n", ISSUE_URL, "complete"] }
    let(:repo_labels) { ["completed"] }

    its(:out) { is_expected.to eq("gh issue edit 7 --repo acme/widgets --add-label completed\n") }
  end

  context "with an unexpected value after complete" do
    let(:argv) { [url, "complete", "now"] }

    its(:code) { is_expected.to eq(2) }
    its(:err) { is_expected.to include("unknown command: complete now") }
  end

  context "when complete names more labels, some of them new to the repository" do
    let(:argv) { [url, "complete", "--label", "shipped", "Needs Docs"] }
    let(:repo_labels) { ["completed", "needs docs"] }
    let(:pr_labels) { ["review-approved"] }

    before { result }

    its(:code) { is_expected.to eq(0) }
    it("adds them all beside what is there") { expect(labels_after).to eq(["review-approved", "completed", "shipped", "Needs Docs"]) }
    it("creates only the missing one, in a colour gh picks") { expect(created).to eq([%w[label create shipped --repo acme/widgets]]) }
    it("changes the labels in one call") { expect(edits).to eq(1) }
  end

  [
    ["--label", "a,b", "--label", "c"],
    ["--label", "a", "b,c"],
    ["--label", "a, b", "c", "A", "Completed"]
  ].each do |names|
    context "with complete #{Shellwords.join(names)}" do
      let(:argv) { [ISSUE_URL, "complete", *names] }

      before { result }

      it("adds each label once") { expect(labels_after).to eq(%w[completed a b c]) }
    end
  end

  # --label must not be a way round the rules that guard the review labels.
  ["review-approved", "Review-Rejected", "review-opsec-ok", "low-risk-ai-mergeable", "do not merge", "review-addressed", "conflicts-resolved", "merged"].each do |name|
    context "when complete --label names #{name}, which has its own command" do
      let(:argv) { [url, "complete", "--label", "shipped", name] }

      before { result }

      its(:code) { is_expected.to eq(2) }
      its(:err) { is_expected.to include("--label cannot set a review label: #{name}", "Usage:") }
      it("fails before calling gh") { expect(state["calls"]).to be_empty }
    end
  end

  context "when --label swallows --dry-run, its own name forgotten" do
    let(:argv) { [url, "complete", "--label", "--dry-run", "shipped"] }

    before { result }

    its(:code) { is_expected.to eq(2) }
    its(:err) { is_expected.to include("--label needs a label name, not --dry-run") }
    it("changes nothing") { expect(state["calls"]).to be_empty }
  end

  context "with a stray word before --label" do
    let(:argv) { [url, "complete", "stray", "--label", "shipped"] }

    its(:code) { is_expected.to eq(2) }
    its(:err) { is_expected.to include("unexpected argument: stray") }
  end

  context "with --label on another command" do
    let(:argv) { [url, "start", "--label", "shipped"] }

    its(:code) { is_expected.to eq(2) }
    its(:err) { is_expected.to include("--label only goes with complete") }
  end

  [["--label"], ["--label", ""], ["--label", " , "]].each do |names|
    context "with complete #{names.inspect}, which names no label" do
      let(:argv) { [url, "complete", *names] }

      its(:code) { is_expected.to eq(2) }
      its(:err) { is_expected.to match(/missing argument: --label|--label needs a label name/) }
    end
  end

  context "with show on an issue" do
    let(:argv) { [ISSUE_URL, "show"] }
    let(:pr_labels) { %w[bug completed] }

    its(:out) { is_expected.to eq("bug\ncompleted\n") }
  end

  context "with a pull request URL that has a tab or query after the number" do
    let(:argv) { ["#{url}/files?w=1", "start"] }

    its(:code) { is_expected.to eq(0) }
  end

  context "with junk run onto the pull request number" do
    let(:argv) { ["#{url}junk", "start"] }

    its(:code) { is_expected.to eq(2) }
    its(:err) { is_expected.to include("not a pull request or issue URL") }
  end

  context "when the verdict replaces a retired review-ok-not-perfect" do
    let(:argv) { [url, "verdict", "passed"] }
    let(:repo_labels) { ["review-ok-not-perfect", "review-passed"] }
    let(:pr_labels) { ["review-ok-not-perfect"] }

    before { result }

    its(:code) { is_expected.to eq(0) }
    it("takes the retired label off") { expect(labels_after).to eq(["review-passed"]) }
  end

  context "with the retired ok-not-perfect verdict" do
    let(:argv) { [url, "verdict", "ok-not-perfect"] }

    before { result }

    its(:code) { is_expected.to eq(2) }
    its(:err) { is_expected.to include("unknown command: verdict ok-not-perfect") }
    it("fails before calling gh") { expect(state["calls"]).to be_empty }
  end

  context "with an unknown verdict" do
    let(:argv) { [url, "verdict", "maybe"] }

    before { result }

    its(:code) { is_expected.to eq(2) }
    its(:err) { is_expected.to include("unknown command: verdict maybe") }
    it("fails before calling gh") { expect(state["calls"]).to be_empty }
  end

  context "with missing arguments" do
    let(:argv) { [url] }

    its(:code) { is_expected.to eq(2) }
    its(:err) { is_expected.to include("missing arguments") }
  end

  context "when gh fails" do
    let(:argv) { [url, "start"] }
    let(:gh_fails) { true }

    its(:code) { is_expected.to eq(1) }
    its(:err) { is_expected.to include("gh pr view failed: HTTP 401: Bad credentials") }
  end

  context "when gh prints something that is not JSON" do
    let(:argv) { [url, "start"] }
    let(:gh_garbage) { true }

    its(:code) { is_expected.to eq(1) }
    its(:err) { is_expected.to start_with("pr-review-labels: gh printed something that is not JSON") }
  end

  context "when gh is not installed" do
    let(:argv) { [url, "start"] }
    let(:extra_env) { { "PATH" => File.join(tmp, "nowhere") } }

    its(:code) { is_expected.to eq(1) }
    its(:err) { is_expected.to include("gh is not on PATH") }
  end

  context "with a stale GH_TOKEN in the environment" do
    let(:argv) { [url, "start"] }
    let(:extra_env) { { "GH_TOKEN" => "stale" } }

    before { result }

    it("never hands it to gh") { expect(state["calls"].map { |c| c["gh_token"] }.uniq).to eq([false]) }
  end

  {
    %w[start] => "review-in-progress",
    %w[verdict approved] => "review-approved",
    %w[verdict passed] => "review-passed",
    %w[verdict rejected] => "review-rejected",
    %w[opsec ok] => "review-opsec-ok",
    %w[opsec issue] => "review-opsec-issue",
    %w[risk low] => "low-risk-ai-mergeable",
    %w[risk human] => "human-should-merge-this",
    %w[conflicts resolved] => "conflicts-resolved",
    %w[complete] => "completed",
    %w[merged] => "merged"
  }.each do |command, label|
    context "with #{command.join(" ")} on an unlabelled pull request" do
      let(:argv) { [url, *command] }

      before { result }

      it("puts on #{label}") { expect([result.code, labels_after]).to eq([0, [label]]) }
    end
  end

  context "on macOS's system Ruby", if: File.executable?("/usr/bin/ruby") do
    let(:argv) { [url, "verdict", "approved"] }
    let(:ruby) { "/usr/bin/ruby" }

    before { result }

    it "exits 0, checks the labels after", :aggregate_failures do
      expect(result.code).to eq(0)
      expect(labels_after).to eq(["review-approved"])
    end
  end
end
