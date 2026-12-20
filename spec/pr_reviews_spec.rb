# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "rbconfig"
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

    # @return [Hash] the GraphQL response for one pull request
    def pull_request(reviews: [], comments: [], threads: [], state: "OPEN")
      { "data" => { "repository" => { "pullRequest" => {
        "number" => 7, "title" => "Add widgets", "url" => "https://github.com/acme/widgets/pull/7",
        "state" => state, "headRefName" => "alan/add-widgets", "headRefOid" => "abc1234", "isDraft" => false,
        "reviewDecision" => nil, "author" => { "login" => "alan" },
        "reviews" => { "nodes" => reviews }, "comments" => { "nodes" => comments },
        "reviewThreads" => { "nodes" => threads }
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

  let(:script) { File.expand_path("../resources/skills/pr-review-cycle/scripts/pr-reviews", __dir__) }
  let(:tmp) { Dir.mktmpdir("pr-reviews") }
  let(:state_path) { File.join(tmp, "state.json") }
  let(:numbers) { ["7"] }
  let(:open_prs) { [7] }
  let(:reviews) { [] }
  let(:comments) { [] }
  let(:threads) { [] }
  let(:pr_state) { "OPEN" }
  let(:graphql) { pull_request(reviews:, comments:, threads:, state: pr_state) }
  let(:finding) { comment("alan", "🔴 `widget` is nil when the cache is cold.", "2026-12-20T10:00:00Z") }

  # Answers the four calls `pending` makes; anything else fails loudly.
  let(:fake_gh) do
    <<~RUBY
      #!#{RbConfig.ruby}
      require "json"
      state = JSON.parse(File.read(ENV.fetch("FAKE_GH_STATE")))
      case ARGV.first(2)
      when %w[repo view] then puts "acme widgets"
      when %w[api user] then puts state.fetch("me")
      when %w[pr list] then state.fetch("open").each { |n| puts n }
      when %w[api graphql]
        number = ARGV.find { |a| a.start_with?("number=") }.split("=").last
        puts JSON.dump(state.fetch("prs").fetch(number))
      else
        warn "fake gh: unexpected \#{ARGV.inspect}"
        exit 3
      end
    RUBY
  end

  before do
    FileUtils.mkdir_p(File.join(tmp, "bin"))
    File.write(File.join(tmp, "bin", "gh"), fake_gh)
    File.chmod(0o755, File.join(tmp, "bin", "gh"))
    File.write(state_path, JSON.dump("me" => "alan", "open" => open_prs, "prs" => { "7" => graphql }))
  end

  after { FileUtils.rm_rf(tmp) }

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
end
