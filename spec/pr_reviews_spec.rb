# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "rspec/its"
require "tmpdir"

module PrReviewsSpec
  # What one run of the script left behind: STDOUT, STDERR and the exit status.
  Result = Data.define(:out, :err, :code) do
    # @return [Array<Hash>] the `pending` JSON
    def prs = JSON.parse(out)

    # @return [Hash] the one pull request asked about
    def pr = prs.fetch(0)
  end

  # Answers every call the script makes; anything else fails loudly. It records
  # the mutations and comments in a log, so a spec can see what would have been
  # sent. Bash and jq rather than Ruby: the script runs it dozens of times.
  FAKE_GH = <<~'BASH'
    #!/usr/bin/env bash
    state=$FAKE_GH_STATE
    command="$1 $2"
    field() { jq -r "$1" "$state"; }
    value() { local prefix=$1 arg; shift; for arg in "$@"; do [[ $arg == "$prefix"* ]] && { echo "${arg#"$prefix"}"; return; }; done; }
    record() { jq -nc "$@" >> "$(field .log)"; }
    if [[ $(jq --arg c "$command" '.fail | any(. == "*" or . == $c)' "$state") == true ]]; then
      echo "fake gh: API rate limit exceeded" >&2
      exit 1
    fi
    case "$command" in
      "repo view") echo "acme widgets" ;;
      "api user") field .me ;;
      "pr list") field '.open[]' ;;
      "pr comment") record --arg n "$3" --rawfile b "$5" '{command: "pr comment", number: $n, body: $b}' ;;
      "api graphql")
        query=$(value query= "$@")
        if [[ $query == *addPullRequestReviewThreadReply* ]]; then
          record --arg t "$(value t= "$@")" --rawfile b "$(value b=@ "$@")" '{command: "reply", thread: $t, body: $b}'
          echo "https://github.com/acme/widgets/pull/7#discussion_r1"
        elif [[ $query == *resolveReviewThread* ]]; then
          record --arg t "$(value t= "$@")" '{command: "resolve", thread: $t}'
          echo true
        else
          counter=$(field .counter)
          surveys=$(( $(cat "$counter" 2>/dev/null || echo 0) + 1 ))
          echo "$surveys" > "$counter"
          if (( surveys > $(field .fail_graphql_after) )); then
            echo "fake gh: API rate limit exceeded" >&2
            exit 1
          fi
          source=prs
          (( surveys > $(field .switch_after) )) && source=later
          jq -c --arg n "$(value number= "$@")" ".$source[\$n]" "$state"
        fi ;;
      *) echo "fake gh: unexpected $*" >&2; exit 3 ;;
    esac
  BASH

  # Builds the GraphQL nodes the script reads, the way GitHub returns them.
  module Nodes
    module_function

    # @param login [String]
    # @param kind [String] "User" or "Bot", GitHub's __typename
    # @return [Hash]
    def author(login, kind) = { "login" => login, "__typename" => kind }

    # @param login [String]
    # @param body [String]
    # @param at [String] ISO 8601 time
    # @param kind [String]
    # @return [Hash] a conversation comment, or one comment in a thread
    def comment(login, body, at, kind: "User")
      { "id" => "C_#{at}", "databaseId" => at.delete("^0-9").to_i, "body" => body, "createdAt" => at,
        "url" => "https://github.com/acme/widgets/pull/7#c#{at}", "author" => author(login, kind) }
    end

    # @return [Hash] a submitted review
    def review(login, body, at, kind: "User")
      { "id" => "R_#{at}", "state" => "COMMENTED", "body" => body, "submittedAt" => at,
        "url" => "https://github.com/acme/widgets/pull/7#r#{at}", "author" => author(login, kind) }
    end

    # @param comments [Array<Hash>]
    # @param resolved [Boolean]
    # @return [Hash] a review thread
    def thread(*comments, resolved: false)
      { "id" => "T_#{comments.first["createdAt"]}", "isResolved" => resolved, "isOutdated" => false,
        "path" => "lib/widget.rb", "line" => 12, "comments" => { "nodes" => comments } }
    end

    # @param more_threads [Boolean] whether GitHub holds review threads beyond the 100 it returned
    # @return [Hash] the GraphQL response for one pull request
    def pull_request(reviews: [], comments: [], threads: [], state: "OPEN", more_threads: false)
      { "data" => { "repository" => { "pullRequest" => {
        "number" => 7, "title" => "Add widgets", "url" => "https://github.com/acme/widgets/pull/7",
        "state" => state, "headRefName" => "alan/add-widgets", "headRefOid" => "abc1234", "isDraft" => false,
        "reviewDecision" => nil, "author" => { "login" => "alan" },
        "reviews" => { "nodes" => reviews }, "comments" => { "nodes" => comments },
        "reviewThreads" => { "pageInfo" => { "hasPreviousPage" => more_threads }, "nodes" => threads }
      } } } }
    end
  end
end

# `pr-reviews` is a bash script over `gh` and `jq`, so it is tested the way it
# is used: run as a process, against a fake `gh` first on PATH that answers from
# a JSON file. Nothing here reaches GitHub. The examples cover the owner's setup,
# where reviewer and implementer post as one login, and the setup where the
# reviewer has a login of its own.
RSpec.describe "resources/skills/pr-review-cycle/scripts/pr-reviews" do
  include PrReviewsSpec::Nodes

  subject(:result) { invoke("pending", *numbers) }

  let(:tmp) { Dir.mktmpdir("pr-reviews") }
  let(:numbers) { ["7"] }
  let(:open_prs) { [7] }
  let(:reviews) { [] }
  let(:comments) { [] }
  let(:threads) { [] }
  let(:pr_state) { "OPEN" }
  let(:more_threads) { false }
  let(:graphql) { pull_request(reviews:, comments:, threads:, state: pr_state, more_threads:) }
  # What the fake `gh` does besides answering from the lets above:
  #   fail: two-word commands that fail ("pr list"), or "*" for every call;
  #   switch_after: the survey after which `api graphql` serves `later` instead;
  #   fail_graphql_after: the survey after which `api graphql` fails.
  let(:gh_options) { {} }
  let(:finding) { comment("alan", "🔴 `widget` is nil when the cache is cold.", "2026-12-20T10:00:00Z") }

  before do
    FileUtils.mkdir_p(File.join(tmp, "bin"))
    File.write(File.join(tmp, "bin", "gh"), PrReviewsSpec::FAKE_GH)
    File.chmod(0o755, File.join(tmp, "bin", "gh"))
    File.write(state_path, JSON.dump(
                             { "me" => "alan", "open" => open_prs, "prs" => { "7" => graphql }, "later" => { "7" => graphql },
                               "fail" => [], "log" => log_path, "counter" => File.join(tmp, "surveys"),
                               "switch_after" => 1_000_000, "fail_graphql_after" => 1_000_000 }.merge(gh_options.transform_keys(&:to_s))
                           ))
  end

  after { FileUtils.rm_rf(tmp) }

  # @return [String] the script under test
  def script = File.expand_path("../resources/skills/pr-review-cycle/scripts/pr-reviews", __dir__)

  # @return [String] the JSON file the fake `gh` answers from
  def state_path = File.join(tmp, "state.json")

  # @return [String] the JSON lines the fake `gh` wrote for each mutation or comment
  def log_path = File.join(tmp, "calls.jsonl")

  # @return [Array<Hash>] the mutations and comments the fake `gh` saw
  def calls = File.readlines(log_path).map { JSON.parse(it) }

  # @param args [Array<String>] the script's arguments
  # @return [PrReviewsSpec::Result]
  def invoke(*)
    env = { "PATH" => "#{tmp}/bin:#{ENV.fetch("PATH")}", "FAKE_GH_STATE" => state_path, "GH_TOKEN" => "stale" }
    out, err, status = Open3.capture3(env, script, *)
    PrReviewsSpec::Result.new(out: out, err: err, code: status.exitstatus)
  end

  context "when a pull request has no reviews, comments or threads" do
    its(:code) { is_expected.to eq(0) }
    it { expect(result.pr).to include("status" => "unreviewed", "reviewed" => false) }
    it { expect(result.pr.values_at("unanswered_threads", "unanswered_reviews", "unanswered_comments")).to all(be_empty) }
  end

  context "when no pull request is open and none is named" do
    let(:numbers) { [] }
    let(:open_prs) { [] }

    its(:code) { is_expected.to eq(0) }
    it { expect(result.prs).to eq([]) }
  end

  context "when the pull request was merged" do
    let(:pr_state) { "MERGED" }

    it { expect(result.pr["status"]).to eq("merged") }
  end

  context "when reviewer and implementer share a login" do
    context "with a finding nobody answered" do
      let(:threads) { [thread(finding)] }

      it { expect(result.pr).to include("status" => "needs-response", "reviewed" => true) }
      it { expect(result.pr["unanswered_threads"].map { it["thread_id"] }).to eq(["T_2026-12-20T10:00:00Z"]) }
    end

    context "with a finding answered by a reply" do
      let(:threads) { [thread(finding, comment("alan", "Fixed in `abc1234`.", "2026-12-20T11:00:00Z"))] }

      it { expect(result.pr).to include("status" => "answered", "reviewed" => true, "unanswered_threads" => []) }
    end

    context "with a finding under a heading, as a review bot writes it" do
      let(:threads) { [thread(comment("alan", "## Bot Review Comment\n\n🛑 Must fix.", "2026-12-20T10:00:00Z"))] }

      it { expect(result.pr["unanswered_threads"].size).to eq(1) }
    end

    context "with a review summary whose findings are list items" do
      let(:reviews) { [review("alan", "## Review\n\n### Must fix\n\n- 🚫 Rewrite the cache.", "2026-12-20T10:00:00Z")] }

      it { expect(result.pr["unanswered_reviews"].map { it["review_id"] }).to eq(["R_2026-12-20T10:00:00Z"]) }
    end

    context "with a review that quotes a bot notice's words" do
      let(:reviews) do
        [review("alan", "🔴 The filter drops anything that says insufficient remaining quota.", "2026-12-20T10:00:00Z")]
      end

      it { expect(result.pr).to include("status" => "needs-response", "reviewed" => true) }
    end

    context "with a verdict comment and no answer after it" do
      let(:comments) { [comment("alan", "❌❌❌❌❌\n\nOne 🔴 blocks.", "2026-12-20T10:00:00Z")] }

      it { expect(result.pr).to include("status" => "needs-response", "reviewed" => true) }
      it { expect(result.pr["unanswered_comments"].size).to eq(1) }
    end

    context "with a verdict comment answered by a later comment" do
      let(:comments) do
        [comment("alan", "✅✅✅✅✅\n\nNothing blocks.", "2026-12-20T10:00:00Z"),
         comment("alan", "Thanks.\n\n> 🤔 a quoted point is not a finding", "2026-12-20T11:00:00Z")]
      end

      it { expect(result.pr).to include("status" => "answered", "unanswered_comments" => []) }
    end

    context "with only the implementer's own plain comments" do
      let(:comments) { [comment("alan", "Rebased on main.", "2026-12-20T10:00:00Z")] }

      it { expect(result.pr).to include("status" => "unreviewed", "reviewed" => false) }
    end
  end

  context "when the reviewer has a login of its own" do
    let(:remark) { comment("ada", "Why is this cached at all?", "2026-12-20T10:00:00Z") }

    context "with a thread the implementer has not answered" do
      let(:threads) { [thread(remark)] }

      it { expect(result.pr).to include("status" => "needs-response", "reviewed" => true) }
    end

    context "with a thread the implementer answered" do
      let(:threads) { [thread(remark, comment("alan", "The API is slow.", "2026-12-20T11:00:00Z"))] }

      it { expect(result.pr["status"]).to eq("answered") }
    end

    context "with a reviewer reply after the implementer's answer" do
      let(:threads) do
        [thread(remark, comment("alan", "The API is slow.", "2026-12-20T11:00:00Z"),
                comment("ada", "Measure it first.", "2026-12-20T12:00:00Z"))]
      end

      it { expect(result.pr["unanswered_threads"].size).to eq(1) }
    end

    context "with a resolved thread" do
      let(:threads) { [thread(remark, resolved: true)] }

      it { expect(result.pr).to include("status" => "answered", "unanswered_threads" => []) }
    end

    context "with a review posted after the implementer's last answer" do
      let(:comments) { [comment("alan", "Answered every point.", "2026-12-20T09:00:00Z")] }
      let(:reviews) { [review("ada", "Two questions inline.", "2026-12-20T10:00:00Z")] }

      it { expect(result.pr["unanswered_reviews"].map { it["author"] }).to eq(["ada"]) }
    end

    context "with a review posted before the implementer's last answer" do
      let(:reviews) { [review("ada", "Two questions inline.", "2026-12-20T10:00:00Z")] }
      let(:comments) { [comment("alan", "Answered every point.", "2026-12-20T11:00:00Z")] }

      it { expect(result.pr).to include("status" => "answered", "unanswered_reviews" => []) }
    end
  end

  context "when a bot only says it did not review" do
    let(:reviews) do
      [review("copilot-pull-request-reviewer", "Copilot was unable to review this pull request because the user " \
                                               "who requested the review has insufficient remaining quota.",
              "2026-12-20T10:00:00Z", kind: "Bot")]
    end
    let(:comments) { [comment("coderabbitai", "Review skipped: draft.", "2026-12-20T10:05:00Z", kind: "Bot")] }

    it { expect(result.pr).to include("status" => "unreviewed", "reviewed" => false, "unanswered_reviews" => []) }
  end

  context "when a person quotes a bot notice's words" do
    let(:reviews) { [review("ada", "Copilot said: Review limit reached. Here is mine instead.", "2026-12-20T10:00:00Z")] }

    it { expect(result.pr).to include("status" => "needs-response", "reviewed" => true) }
  end

  context "when reviewer and implementer share a login and the reviewer rejects a rebuttal" do
    let(:rebuttal) { comment("alan", "The cache is warmed in `boot`, see lib/boot.rb:3.", "2026-12-20T11:00:00Z") }

    context "with a reply that opens with the finding's emoji" do
      let(:threads) { [thread(finding, rebuttal, comment("alan", "🔴 `boot` never runs in the worker.", "2026-12-20T12:00:00Z"))] }

      it { expect(result.pr).to include("status" => "needs-response") }
      it { expect(result.pr["unanswered_threads"].size).to eq(1) }
    end

    context "with a reply in plain text" do
      let(:threads) { [thread(finding, rebuttal, comment("alan", "No: `boot` never runs in the worker.", "2026-12-20T12:00:00Z"))] }

      it { expect(result.pr).to include("status" => "answered", "unanswered_threads" => []) }
    end

    context "with a rebuttal the reviewer accepts in plain text" do
      let(:threads) { [thread(finding, rebuttal, comment("alan", "Agreed, the warm-up covers it.", "2026-12-20T12:00:00Z"))] }

      it { expect(result.pr["status"]).to eq("answered") }
    end

    context "with a rebuttal the reviewer accepts with a leading thumbs-up" do
      let(:threads) { [thread(finding, rebuttal, comment("alan", "👍 The warm-up covers it.", "2026-12-20T12:00:00Z"))] }

      it { expect(result.pr["status"]).to eq("needs-response") }
    end
  end

  context "when the pull request was closed" do
    let(:pr_state) { "CLOSED" }

    it { expect(result.pr["status"]).to eq("closed") }
  end

  context "when no pull request is named" do
    let(:numbers) { [] }

    it { expect(result.prs.map { it["number"] }).to eq([7]) }
  end

  context "when a call of the survey fails" do
    let(:numbers) { [] }

    ["repo view", "api user", "pr list", "api graphql"].each do |command|
      context "with `gh #{command}` failing" do
        let(:gh_options) { { fail: [command] } }

        it "exits 4, says 'API rate limit exceeded'", :aggregate_failures do
          expect(result.code).to eq(4)
          expect(result.out).to be_empty
          expect(result.err).to include("API rate limit exceeded", "survey failed")
        end
      end
    end
  end

  context "when the pull request has more review threads than one page holds" do
    let(:more_threads) { true }

    its(:code) { is_expected.to eq(4) }
    its(:err) { is_expected.to include("more than 100 review threads") }
  end

  describe "reply" do
    subject(:result) { invoke("reply", "T_1", body_file) }

    let(:body_file) { File.join(tmp, "body.md") }
    let(:body) { "Fixed in `abc1234`.\n" }

    before { File.write(body_file, body) }

    its(:code) { is_expected.to eq(0) }
    its(:out) { is_expected.to eq("https://github.com/acme/widgets/pull/7#discussion_r1\n") }
    it { result; expect(calls).to eq([{ "command" => "reply", "thread" => "T_1", "body" => body }]) }

    context "with an empty body file" do
      let(:body) { "" }

      its(:code) { is_expected.to eq(2) }
      its(:err) { is_expected.to include("empty body file") }
      it { result; expect(File.exist?(log_path)).to be(false) }
    end

    context "when GitHub refuses" do
      let(:gh_options) { { fail: ["api graphql"] } }

      its(:code) { is_expected.to eq(1) }
    end

    context "without a body file" do
      subject(:result) { invoke("reply", "T_1") }

      its(:code) { is_expected.to eq(2) }
      its(:err) { is_expected.to include("pr-reviews pending") }
    end
  end

  describe "resolve" do
    subject(:result) { invoke("resolve", "T_1") }

    its(:code) { is_expected.to eq(0) }
    its(:out) { is_expected.to eq("true\n") }
    it { result; expect(calls).to eq([{ "command" => "resolve", "thread" => "T_1" }]) }

    context "without a thread" do
      subject(:result) { invoke("resolve") }

      its(:code) { is_expected.to eq(2) }
    end
  end

  describe "comment" do
    subject(:result) { invoke("comment", "7", body_file) }

    let(:body_file) { File.join(tmp, "body.md") }
    let(:body) { "Fixed in `abc1234`.\n" }

    before { File.write(body_file, body) }

    its(:code) { is_expected.to eq(0) }
    it { result; expect(calls).to eq([{ "command" => "pr comment", "number" => "7", "body" => body }]) }

    context "with an empty body file" do
      let(:body) { "" }

      its(:code) { is_expected.to eq(2) }
      its(:err) { is_expected.to include("empty body file") }
      it { result; expect(File.exist?(log_path)).to be(false) }
    end

    context "without a body file" do
      subject(:result) { invoke("comment", "7") }

      its(:code) { is_expected.to eq(2) }
    end
  end

  describe "an unknown or missing command" do
    ["nonsense", nil].each do |command|
      context "with #{command.inspect}" do
        subject(:result) { invoke(*command) }

        its(:code) { is_expected.to eq(2) }
        its(:err) { is_expected.to include("pr-reviews pending") }
      end
    end
  end

  describe "wait" do
    subject(:result) { invoke("wait", *options) }

    let(:options) { %w[--interval 1 --idle 5] }
    let(:waiting_thread) { thread(finding) }

    def nothing_new = have_attributes(code: 3, out: "", err: include("nothing new"))
    def survey_failure = have_attributes(code: 4, err: include("API rate limit exceeded"))

    context "when a review arrives while it polls" do
      let(:gh_options) { { switch_after: 1, later: pull_request(threads: [waiting_thread]).then { { "7" => it } } } }

      it { expect(result).to have_attributes(code: 0) }
      it { expect(result.pr).to include("status" => "needs-response") }
    end

    context "when only an item that was there at the start is waiting" do
      let(:threads) { [waiting_thread] }
      let(:options) { %w[--interval 1 --idle 2] }

      it { expect(result).to nothing_new }
    end

    context "when the deadline falls before the idle window ends" do
      let(:options) { ["--interval", "1", "--idle", "60", "--deadline", (Time.now.to_i + 2).to_s] }

      it { expect(result).to nothing_new }
    end

    context "when the deadline has passed" do
      let(:options) { ["--deadline", (Time.now.to_i - 5).to_s] }

      it { expect(result).to nothing_new }
    end

    context "when the interval is as long as the idle window" do
      let(:options) { %w[--interval 1 --idle 1] }

      it { expect(result).to nothing_new }
    end

    context "when the first survey fails" do
      let(:gh_options) { { fail: ["*"] } }

      it { expect(result).to survey_failure }
      it { expect(result.err).not_to include("nothing new") }
    end

    context "when a later survey fails" do
      let(:gh_options) { { fail_graphql_after: 1 } }

      it { expect(result).to survey_failure }
      it { expect(result.err).not_to include("nothing new") }
    end

    [%w[--bogus 1], %w[--idle], %w[--interval soon], %w[--deadline -3]].each do |bad|
      context "with the options #{bad.join(" ")}" do
        let(:options) { bad }

        it { expect(result).to have_attributes(code: 2, err: include("pr-reviews pending")) }
      end
    end
  end
end
