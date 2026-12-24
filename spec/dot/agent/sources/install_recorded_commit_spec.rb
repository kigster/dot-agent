# frozen_string_literal: true

require_relative "sandbox"

# Which commit of a repository is installed: `install` stays at the recorded
# one, and `refresh` moves it.
RSpec.describe Dot::Agent::Sources, "#install, recorded commit" do
  subject(:sources) { described_class.new(paths:, reporter:, runner:) }

  include_context "with a sources sandbox"

  let(:repo) { upstream(%w[alpha]) }
  let(:source) { { "name" => "up", "type" => "skills", "repo" => repo } }
  let(:config) { { "sources" => [source] } }
  let(:clone) { File.join(paths.staging, "up") }
  let(:commits_file) { File.join(paths.profile, "config", "source-commits.csv") }
  let(:first) { head(repo) }
  let(:latest) { head(repo) }

  # @param dir [String]
  # @return [String] the commit checked out
  def head(dir) = git(dir, "rev-parse", "HEAD").chomp

  # @return [String, nil] the recorded commit
  def recorded = File.read(commits_file)[/^up,[^,]*,(\h+)/, 1]

  # @param skill [String]
  # @return [void]
  def publish(skill)
    write_skill(File.join(repo, "skills", skill))
    HermeticGit.commit_all(repo)
  end

  # Upstream forgets the commit it had: the next one does not follow from it.
  #
  # @return [void]
  def force_push
    git(repo, "checkout", "-q", "--orphan", "again")
    publish("omega")
    git(repo, "branch", "-q", "-M", "again", "main")
    git(repo, "reflog", "expire", "--expire=now", "--all")
    git(repo, "gc", "-q", "--prune=now")
  end

  # @return [void]
  def lose_the_work_directory = FileUtils.rm_rf(paths.work)

  before do
    first
    sources.install
  end

  it("records the commit of a new clone") { expect(recorded).to eq(first) }
  it { expect(output).to include("config/source-commits.csv is updated; `dota local commit` commits it") }

  describe "when upstream has moved" do
    before { publish("beta") }

    describe "and install runs again" do
      before { sources.install }

      it { expect([head(clone), recorded, installed_skills]).to eq([first, first, %w[alpha]]) }
      it("says where it is") { expect(output).to include("up: at #{first[0, 8]}, as recorded") }
    end

    describe "and install --refetch clones again" do
      before { sources.install(refetch: true) }

      it "shows what waits", :aggregate_failures do
        expect([head(clone), recorded, installed_skills]).to eq([first, first, %w[alpha]])
        expect(sources.list).to include("[#{first[0, 8]}, 1 newer commit at the last fetch: run `dota refresh`]")
      end
    end

    describe "and another machine installs" do
      before do
        lose_the_work_directory
        sources.install
      end

      it { expect([head(clone), installed_skills]).to eq([first, %w[alpha]]) }
    end

    describe "and refresh runs" do
      before { sources.refresh }

      it "gives the whole result", :aggregate_failures do
        expect([head(clone), recorded, installed_skills]).to eq([latest, latest, %w[alpha beta]])
        expect(sources.list).to include("[#{latest[0, 8]}]")
      end
    end

    describe "and refresh is only tried" do
      before { sources.refresh(dry_run: true) }

      it { expect([head(clone), recorded]).to eq([first, first]) }
    end

    it "changes nothing when what refresh found cannot be installed", :aggregate_failures do
      File.symlink("/etc", File.join(repo, "skills", "escape"))
      HermeticGit.commit_all(repo)
      sources.refresh
      expect(output).to include("✗")
      expect(recorded).to eq(first)
    end
  end

  # What a pull brings when another machine refreshed.
  describe "when the profile records another commit" do
    before do
      publish("beta")
      File.write(commits_file, File.read(commits_file).sub(first, latest))
    end

    it("is said by list") { expect(sources.list).to include("[#{first[0, 8]}, recorded #{latest[0, 8]}: run `dota install --overwrite`]") }

    it "is fetched by install" do
      sources.install
      expect([head(clone), installed_skills]).to eq([latest, %w[alpha beta]])
    end

    it "is only announced by a dry run", :aggregate_failures do
      sources.install(dry_run: true)
      expect(output).to include("up: would go to the recorded commit #{latest[0, 8]}")
      expect(head(clone)).to eq(first)
    end

    it "is reported when it cannot be fetched", :aggregate_failures do
      File.rename(repo, "#{repo}-gone")
      sources.install
      expect(output).to include("up: git fetch failed")
      expect([head(clone), installed_skills]).to eq([first, %w[alpha]])
    end
  end

  describe "when the recorded commit is gone upstream" do
    before { force_push }

    it "needs nothing from upstream where it is checked out" do
      sources.install
      expect(output).not_to include("✗")
    end

    describe "and a new machine installs" do
      before do
        lose_the_work_directory
        sources.install
      end

      it "installs nothing else in its place, keeps the record", :aggregate_failures do
        expect(output).to include("✗ up: the recorded commit #{first[0, 8]} is no longer in #{repo}. `dota refresh` moves on to the newest one")
        expect(installed_skills).to be_empty
        expect(recorded).to eq(first)
      end

      it "is over after refresh" do
        sources.refresh
        expect([recorded, installed_skills]).to eq([latest, %w[alpha omega]])
      end
    end

    it "is over after refresh where it was checked out" do
      sources.refresh
      expect([head(clone), recorded]).to eq([latest, latest])
    end
  end

  # A branch upstream deleted still serves its commit to who asks for it.
  describe "when no branch leads to the recorded commit any more" do
    let(:side) { git(repo, "commit-tree", "-p", first, "-m", "side", "#{first}^{tree}").chomp }

    before do
      File.write(commits_file, File.read(commits_file).sub(first, side))
      sources.install
    end

    it("is fetched all the same") { expect(head(clone)).to eq(side) }
  end

  it "needs no network when it is at the recorded commit", :aggregate_failures do
    File.rename(repo, "#{repo}-gone")
    sources.install
    expect(output).not_to include("✗")
    expect(sources.list).to include("[#{head(clone)[0, 8]}]")
  end

  it "records the commit a machine has, when the profile records none", :aggregate_failures do
    File.delete(commits_file)
    publish("beta")
    sources.install
    expect([recorded, head(clone)]).to eq([first, first])
  end

  it "says that an edited clone is in the way, and what helps" do
    File.write(File.join(clone, "skills", "alpha", "SKILL.md"), "edited")
    File.write(File.join(repo, "skills", "alpha", "SKILL.md"), "newer")
    HermeticGit.commit_all(repo)
    sources.refresh
    expect(output).to match(/up: git checkout failed: .*`dota install --refetch` clones it again/)
  end

  it "follows the default branch upstream has now" do
    git(repo, "checkout", "-q", "-b", "trunk")
    publish("beta")
    sources.refresh
    expect(recorded).to eq(latest)
  end

  describe "when the source has another address" do
    let(:moved) { upstream(%w[gamma], name: "moved") }

    before { write_yaml(local_config, "sources" => [source.merge("repo" => moved)]) }

    it "clones that, and records its commit", :aggregate_failures do
      sources.install
      expect([head(clone), installed_skills]).to eq([head(moved), %w[gamma]])
      expect(File.readlines(commits_file).drop(1)).to match([/\Aup,#{moved},#{head(moved)},/])
    end

    it "says so in a dry run" do
      sources.install(dry_run: true)
      expect(output).to include("up: cloning #{moved}")
    end
  end

  # git writes an absolute path into the clone, so the two never read the same.
  describe "when the address is a relative path" do
    let(:source) { super().merge("repo" => Pathname(repo).relative_path_from(Dir.pwd).to_s) }

    it "clones once" do
      sources.install
      expect(output.scan("up: cloning").size).to eq(1)
    end

    # A clone made before dota kept the address has only what git wrote.
    describe "and the clone has only git's absolute path" do
      before { git(clone, "config", "--unset", Dot::Agent::Sources::Clone::ADDRESS) }

      it "keeps it, offline and from another directory too", :aggregate_failures do
        File.rename(repo, "#{repo}-gone")
        Dir.chdir(paths.staging) { sources.install }
        expect(output.scan("up: cloning").size).to eq(1)
        expect(output).not_to include("✗")
      end

      it "clones again when that path ends otherwise" do
        git(clone, "config", "remote.origin.url", "#{repo}-other")
        sources.install
        expect(output.scan("up: cloning").size).to eq(2)
      end
    end
  end

  # `clone.defaultRemoteName` calls it something other than origin.
  describe "when git names remotes otherwise" do
    around do |example|
      before = ENV.fetch("GIT_CONFIG_GLOBAL")
      Dir.mktmpdir do |dir|
        ENV["GIT_CONFIG_GLOBAL"] = File.join(dir, "gitconfig").tap { File.write(it, "[clone]\n\tdefaultRemoteName = theirs\n") }
        example.run
      ensure
        ENV["GIT_CONFIG_GLOBAL"] = before
      end
    end

    it "refreshes all the same", :aggregate_failures do
      publish("beta")
      sources.refresh
      expect(output).not_to include("✗")
      expect(recorded).to eq(latest)
    end
  end

  it "forgets a source the configuration no longer has" do
    write_yaml(local_config, "sources" => [])
    sources.install
    expect(File.readlines(commits_file).size).to eq(1)
  end

  it "refuses a damaged record before anything runs", :aggregate_failures do
    File.write(commits_file, "source,repo,commit,recorded_at\nup,#{repo},main,2026-01-01T00:00:00Z\n")
    expect { sources.refresh }.to raise_error(Dot::Agent::ConfigError, /source-commits\.csv is not a list of commits/)
    expect { sources.list }.to raise_error(Dot::Agent::ConfigError)
  end
end
