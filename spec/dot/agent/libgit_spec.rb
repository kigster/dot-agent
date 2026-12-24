# frozen_string_literal: true

require "stringio"
require_relative "checkout/profile_repository"

# Every question is asked twice, of rugged and of git, about the same
# repository: both must give the same answer.
RSpec.describe Dot::Agent::Libgit do
  include_context "with a hermetic git"

  let(:bare) { ProfileRepository.create(root) }
  let(:directory) { File.join(root, "profile") }
  let(:runner) { Dot::Agent::Sources::Runner.new }
  let(:profile) { Dot::Agent::ProfileGit.new(directory:, runner:) }
  let(:source) { Dot::Agent::Sources::Clone.new(checkout: nil, runner:, reporter: nil, labels: nil, dry_run: false) }

  before { HermeticGit.git(root, "clone", "--quiet", bare, directory) }
  after { described_class.available = nil }

  # @return [String]
  def git(*) = HermeticGit.git(directory, *).chomp

  # @param name [String]
  # @return [String] the commit
  def commit(name)
    File.write(File.join(directory, "#{name}.md"), "#{name}\n")
    HermeticGit.commit_all(directory, name)
    git("rev-parse", "HEAD")
  end

  # @return [Hash{Symbol => Object}] what a profile is asked, and the answers
  def answers
    asked = Dot::Agent::ProfileGit.new(directory:, runner:)
    first = git("rev-list", "--max-parents=0", "HEAD").lines.first&.chomp
    { head: asked.head, upstream: asked.upstream, tracked: asked.tracked, origin: asked.origin?, unpushed: asked.unpushed?, tags: asked.tags,
      merge_base: asked.merge_base("HEAD", "origin/main"), older: asked.ancestor?(first, "HEAD"), newer: asked.ancestor?("HEAD", first),
      unknown: asked.ancestor?("0" * 40, "HEAD"), ahead: asked.count("HEAD", without: "refs/remotes/origin/*"), nested: asked.send(:nested_repositories),
      settled: refusal { asked.settled!("go on") } }
  end

  # @return [String, nil]
  def refusal
    yield && nil
  rescue Dot::Agent::ConfigError => e
    e.message
  end

  # @return [Array(Hash, Hash)] rugged's answers and git's
  # @raise [RuntimeError] when rugged does not answer, and git would be compared with itself
  def both
    described_class.available = nil
    described_class.new(directory).head { raise "rugged did not answer" }
    [true, false].map do |available|
      described_class.available = available
      answers
    end
  end

  {
    "as it was cloned" => -> {},
    "with commits origin lacks, and tags" => lambda {
      commit("one")
      git("tag", "light")
      git("tag", "-a", "heavy", "-m", "A tag with a message")
      commit("two")
    },
    "behind origin" => lambda {
      commit("one")
      git("push", "origin", "HEAD")
      git("reset", "--hard", "--quiet", "HEAD~1")
    },
    "on a branch without an upstream" => -> { git("switch", "--quiet", "-c", "side/branch") },
    "on a detached HEAD" => -> { git("checkout", "--quiet", "--detach") },
    "with a merge in conflict" => lambda {
      git("switch", "--quiet", "-c", "side")
      File.write(File.join(directory, "clash.md"), "side\n")
      HermeticGit.commit_all(directory, "side")
      git("switch", "--quiet", "main")
      File.write(File.join(directory, "clash.md"), "main\n")
      HermeticGit.commit_all(directory, "main")
      HermeticGit.run(directory, "merge", "side")
    },
    "with a HEAD that is a link, as old gits made it" => lambda {
      head = File.join(directory, ".git/HEAD")
      File.delete(head)
      File.symlink("refs/heads/main", head)
    },
    "with packed references" => lambda {
      git("tag", "light")
      git("pack-refs", "--all")
    },
    "with a repository inside" => -> { HermeticGit.git(directory, "init", "--quiet", "inner").then { commit("beside") } }
  }.each do |state, make|
    it "answers as git does #{state}" do
      instance_exec(&make)
      mine, gits = both
      expect(mine).to eq(gits)
    end
  end

  it "starts no git for a question", :aggregate_failures do
    described_class.available = true
    allow(runner).to receive(:capture).and_raise("asked git")
    answered = %i[head upstream tracked origin? unpushed? tags].to_h { |question| [question, profile.public_send(question)] }
    expect(answered).to include(origin?: true, unpushed?: false, tags: [])
  end

  it "has git answer when the repository cannot be read" do
    described_class.available = true
    expect(described_class.new(File.join(root, "nowhere")).head { "from git" }).to eq("from git")
  end

  # Git reports a commit that is gone, so it has to be asked.
  it "has git answer when the commit checked out is missing", :aggregate_failures do
    head = git("rev-parse", "HEAD")
    FileUtils.rm_rf(File.join(directory, ".git/objects", head[0, 2], head[2..]))
    expect(described_class.new(directory).head { "from git" }).to eq("from git")
  end

  it "has git answer when a branch follows two others" do
    git("config", "--add", "branch.main.merge", "refs/heads/other")
    expect(described_class.new(directory).upstream { "from git" }).to eq("from git")
  end

  describe "when Ctrl-C ends the installation" do
    let(:loader) { instance_double(described_class::Loader) }

    it "looks for rugged once", :aggregate_failures do
      allow(described_class::Loader).to receive(:new).and_return(loader)
      allow(loader).to receive(:call).and_raise(Interrupt)
      described_class.available = nil
      expect { described_class.new(directory).head { "from git" } }.to raise_error(Interrupt)
      expect(loader).to have_received(:call).once
    end
  end

  it "counts what the first reaches and the second does not", :aggregate_failures do
    described_class.available = true
    %w[one two].each { commit(it) }
    libgit = described_class.new(directory)
    expect(libgit.count("HEAD", without: "origin/main") { nil }).to eq(2)
    expect(libgit.count("origin/main", without: "HEAD") { nil }).to eq(0)
  end
end
