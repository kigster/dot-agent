# frozen_string_literal: true

require_relative "../../../../support/github_addresses"
require_relative "../../../../support/terminal_session"

# What `local generate` asks about a repository that exists, on a real terminal.
RSpec.describe "dota local generate REPO, asking" do # rubocop:disable RSpec/DescribeClass
  include_context "with github.com on this disk"

  let(:files) { {} }
  let(:switches) { ["exists"] }
  let(:session) { TerminalSession.new(world_environment, "local", "generate", address) }

  before do
    switches.each { |marker| FileUtils.touch(File.join(state, marker)) }
    on_github(files)
    session.wait_for(question)
  end

  after { session.close }

  shared_examples "no agreement" do |answers|
    answers.each do |name, (keys, status)|
      it "takes #{name} as giving up, and leaves everything alone", :aggregate_failures do
        expect(session.press(*keys).finish.exitstatus).to eq(status)
        expect(File).not_to exist(File.join(home, ".config"))
        expect(HermeticGit.git(remote_repository, "log", "--format=%s", "--all")).not_to include("Start my dot-agent profile")
      end
    end
  end

  describe "about a blank one" do
    let(:question) { %r{exists and is blank\. Push your profile there\? \(Y/n\)} }

    { "Enter" => ["\r"], "y" => %W[y \r] }.each do |name, keys|
      it "takes #{name} as a yes", :aggregate_failures do
        expect(session.press(*keys).finish.exitstatus).to eq(0)
        expect(remote_subjects).to eq("Start my dot-agent profile\n")
      end
    end

    it_behaves_like "no agreement", "n" => [%W[n \r], 0], "Ctrl-D" => [["\x04"], 0], "Ctrl-C" => [["\x03"], 130]
  end

  describe "about one that holds something else" do
    let(:files) { { "README.md" => "Mine\n" } }
    let(:question) { %r{Overwrite \S+ with your profile\? \(y/N\)} }

    it "replaces its default branch on a yes, and no other", :aggregate_failures do
      expect(session.press("y", "\r").finish.exitstatus).to eq(0)
      expect(HermeticGit.git(remote_repository, "log", "--format=%s", "trunk")).to eq("Start my dot-agent profile\n")
      expect(HermeticGit.git(remote_repository, "for-each-ref", "--format=%(refname:short)")).to eq("other\ntrunk\n")
      expect(HermeticGit.git(profile, "status", "--short", "--branch")).to eq("## trunk...origin/trunk\n")
    end

    it "says what would be lost" do
      expect(session.seen).to match(/its branch trunk, now at #{HermeticGit.git(remote_repository, "rev-parse", "trunk")[0, 12]}, and that history is lost; other branches and tags stay/)
    end

    # The answer was about what was shown.
    it "overwrites nothing that arrived while it asked", :aggregate_failures do
      HermeticGit.git(File.join(root, "seed"), "commit", "--quiet", "--allow-empty", "-m", "Newer")
      HermeticGit.git(File.join(root, "seed"), "push", "--quiet", remote_repository, "trunk")
      expect(session.press("y", "\r").finish.exitstatus).to eq(78)
      expect(remote_subjects).to eq("Newer\nSomething else\n")
    end

    it_behaves_like "no agreement", "Enter" => [["\r"], 0], "n" => [%W[n \r], 0], "Ctrl-D" => [["\x04"], 0], "Ctrl-C" => [["\x03"], 130]
  end

  describe "about one that holds a profile" do
    let(:files) { { ".dot-agent.yml" => "type: personal-profile\n" } }
    let(:question) { %r{is a dot-agent profile already\. Clone it to this machine\? \(Y/n\)} }

    it "clones it on Enter", :aggregate_failures do
      expect(session.press("\r").finish.exitstatus).to eq(0)
      expect(HermeticGit.git(profile, "log", "--format=%s")).to eq("Something else\n")
    end

    it_behaves_like "no agreement", "n" => [%W[n \r], 0], "Ctrl-D" => [["\x04"], 0], "Ctrl-C" => [["\x03"], 130]
  end

  describe "about a blank one gh cannot vouch for" do
    let(:switches) { ["view-broken"] }
    let(:question) { %r{exists and is blank, and dota cannot tell whether it is private\. Push your profile there\? \(y/N\)} }

    it { expect(session.seen).to include("cannot tell whether alan-turing/my-dot-agent-config is public: gh did not answer") }

    it_behaves_like "no agreement", "Enter" => [["\r"], 0]
  end
end
