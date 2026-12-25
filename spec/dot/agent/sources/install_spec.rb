# frozen_string_literal: true

require "json"
require_relative "sandbox"

# The installer run in-process against throwaway git repositories, a
# throwaway home and a throwaway work directory: skills, plugin and plugins
# sources. Command sources are in install_command_spec.rb.
RSpec.describe Dot::Agent::Sources, "#install" do
  subject(:sources) { described_class.new(paths:, reporter:, runner:) }

  include_context "with a sources sandbox"

  let(:skills) { %w[alpha beta gamma] }
  let(:repo) { upstream(skills) }
  let(:source) { { "name" => "up", "type" => "skills", "repo" => repo, "path" => "skills" } }
  let(:config) { { "sources" => [source] } }

  describe "with no filter" do
    before { sources.install }

    it { expect(installed_skills).to eq(%w[alpha beta gamma]) }
    it { expect(File.symlink?(File.join(paths.skills, "alpha"))).to be(true) }
  end

  describe "what it says it assembled" do
    subject(:assembly) { sources.install }

    let(:config) { { "sources" => [source, { "name" => "lost", "type" => "skills", "repo" => File.join(repo, "nowhere") }] } }

    its(:owners) { is_expected.to eq("skills/alpha" => "up", "skills/beta" => "up", "skills/gamma" => "up") }
    its(:configured) { is_expected.to eq(%w[up lost]) }
    it("leaves out a source it could not fetch") { expect(assembly.reconciled).to eq(%w[up]) }

    describe "to a run that assembles nothing" do
      before { sources.install }

      it { expect(sources.assembled).to have_attributes(owners: assembly.owners, reconciled: []) }
    end
  end

  describe "include_skills" do
    before { sources.install }

    describe "when it names some of them" do
      let(:source) { super().merge("include_skills" => "/\\A(alpha|gamma)\\z/") }

      it { expect(installed_skills).to eq(%w[alpha gamma]) }
    end

    describe "when it is written with flags" do
      let(:skills) { %w[Alpha beta] }
      let(:source) { super().merge("include_skills" => "/alpha/i") }

      it { expect(installed_skills).to eq(%w[Alpha]) }
    end

    describe "when the skills sit under a category" do
      let(:skills) { %w[engineering/alpha deprecated/beta] }
      let(:source) { super().merge("include_skills" => "/\\Aalpha\\z/") }

      it("matches the installed name, not the path inside the source") { expect(installed_skills).to eq(%w[alpha]) }
    end
  end

  describe "exclude_skills" do
    let(:source) { super().merge("exclude_skills" => "/\\Abeta\\z/") }

    before { sources.install }

    it { expect(installed_skills).to eq(%w[alpha gamma]) }
    it { expect(output).to include("exclude_skills /\\Abeta\\z/ skipped 1 of 3: beta") }
  end

  # Both filters at once, which is how you say "all of it except that one".
  # Order is the meaning: the rules apply top to bottom and the last one to
  # match a name decides.
  describe "both filters on one source" do
    before { sources.install }

    describe "when include is written first" do
      let(:source) { super().merge("include_skills" => "/.*/", "exclude_skills" => "/\\Abeta\\z/") }

      it { expect(installed_skills).to eq(%w[alpha gamma]) }
    end

    describe "when exclude is written first" do
      let(:source) { super().merge("exclude_skills" => "/.*/", "include_skills" => "/\\Abeta\\z/") }

      it { expect(installed_skills).to eq(%w[beta]) }
    end
  end

  describe "a plugin source" do
    let(:skills) { %w[alpha beta] }
    let(:source) { { "name" => "up", "type" => "plugin", "repo" => repo, "include_skills" => "/\\Aalpha\\z/" } }

    before { sources.install }

    it("filters the fan-out into skills/") { expect(installed_skills).to eq(%w[alpha]) }
    it("keeps the bundle whole") { expect(children(File.join(paths.plugins, "up", "skills"))).to eq(%w[alpha beta]) }
  end

  describe "a plugin source whose bundle a filter excludes" do
    let(:repo) { upstream(%w[alpha], under: "pstack/skills") }
    let(:source) { { "name" => "pstack", "type" => "plugin", "repo" => repo, "path" => "pstack", "exclude_plugins" => "/\\Apstack\\z/" } }

    before { sources.install }

    it { expect(installed_plugins).to be_empty }
    it { expect(installed_skills).to be_empty }
  end

  # A marketplace repository is a directory of bundles rather than one
  # bundle: one entry and one clone instead of one of each per bundle.
  describe "type: plugins" do
    let(:bundles) { %w[quota ledger] }
    let(:source) { { "name" => "market", "type" => "plugins", "repo" => marketplace(bundles), "path" => "plugins" } }

    before { sources.install }

    it { expect(installed_plugins).to eq(%w[ledger quota]) }
    it { expect(installed_skills).to eq(%w[ledger-skill quota-skill]) }

    describe "when the filters narrow it, in the order written" do
      let(:bundles) { %w[quota ledger tax] }
      let(:source) { super().merge("include_plugins" => "/.*/", "exclude_plugins" => "/\\Aledger\\z/") }

      it { expect(installed_plugins).to eq(%w[quota tax]) }
    end

    describe "when adopt: plugins stops the fan-out" do
      let(:source) { super().merge("adopt" => ["plugins"]) }

      it { expect(installed_plugins).to eq(%w[ledger quota]) }
      it { expect(installed_skills).to be_empty }
    end
  end

  describe "tightening a filter after the fact" do
    let(:tightened) { source.merge("include_skills" => "/\\Abeta\\z/") }

    before do
      sources.install
      write_yaml(local_config, "sources" => [tightened])
      sources.install
    end

    it("unlinks what it no longer installs") { expect(installed_skills).to eq(%w[beta]) }
    it { expect(output).to include("skills/alpha: dropped by up") }

    describe "when the source is a marketplace" do
      let(:source) { { "name" => "market", "type" => "plugins", "repo" => marketplace(%w[quota ledger]), "path" => "plugins" } }
      let(:tightened) { source.merge("exclude_plugins" => "/\\Aledger\\z/") }

      it("removes the bundle copy") { expect(installed_plugins).to eq(%w[quota]) }
    end

    describe "when the source could not be enumerated" do
      let(:tightened) { source.merge("path" => "nowhere") }

      it("leaves its skills alone") { expect(installed_skills).to eq(%w[alpha beta gamma]) }
      it { expect(output).to include(".sources/up/nowhere does not exist") }
    end
  end

  # A link inside the repository would point somewhere else, or nowhere, from plugins/.
  describe "a bundle that holds a symlink" do
    let(:market) { marketplace(%w[quota]) }
    let(:source) { { "name" => "market", "type" => "plugins", "repo" => market, "path" => "plugins" } }
    let(:shared) { File.join(paths.plugins, "quota", "shared") }

    before do
      FileUtils.mkdir_p(File.join(market, "plugins", "shared"))
      File.write(File.join(market, "plugins", "shared", "notes.md"), "notes")
      File.symlink("../shared", File.join(market, "plugins", "quota", "shared"))
      HermeticGit.commit_all(market)
      sources.install
    end

    it("copies what it leads to") { expect(File.read(File.join(shared, "notes.md"))).to eq("notes") }
    it { expect(File.symlink?(shared)).to be(false) }
  end

  describe "a plugin that is a whole repository" do
    let(:source) { { "name" => "up", "type" => "plugin", "repo" => repo } }

    before { sources.install }

    it("leaves git's own files behind") { expect(children(File.join(paths.plugins, "up"))).to eq(%w[skills]) }
  end

  describe "filters that take too long together, each match being short" do
    let(:source) { super().merge("exclude_skills" => "/nothing/") }

    before do
      stub_const("Dot::Agent::Sources::FilterClock::LIMIT", 0.0)
      sources.install
    end

    it { expect(output).to include("up: a filter took too long to match") }
    it { expect(installed_skills).to be_empty }
  end

  # Upstream moved its skills: what was linked leads nowhere now.
  describe "a source whose path is gone after a pull" do
    before do
      sources.install
      File.rename(File.join(repo, "skills"), File.join(repo, "elsewhere"))
      HermeticGit.commit_all(repo)
      sources.refresh
    end

    it { expect(output).to include("up: .sources/up/skills does not exist") }
    it("removes nothing") { expect(installed_skills).to eq(%w[alpha beta gamma]) }

    it "lets the copy go on, and keeps what ~/.agents has" do
      write_skill(File.join(paths.agents, "skills", "alpha"))
      write_skill(File.join(paths.skills, "other"))
      Dot::Agent::Copier.new(paths: paths.with(resources: Dot::Agent::Paths.default.resources), reporter:).call
      expect(children(File.join(paths.agents, "skills"))).to eq(%w[alpha other])
    end
  end

  describe "a source that has a skill twice, and lacks one it had" do
    before do
      sources.install
      FileUtils.rm_rf(File.join(repo, "skills", "alpha"))
      write_skill(File.join(repo, "skills", "more", "beta"))
      HermeticGit.commit_all(repo)
      sources.refresh
    end

    it("removes nothing, since it failed") { expect(installed_skills).to include("alpha") }
    it { expect(output).not_to include("dropped by up") }
  end

  describe "a filter that takes too long to match" do
    let(:skills) { ["#{"a" * 40}!", "beta"] }
    let(:source) { super().merge("include_skills" => "/\\A(a+)+\\1\\z/") }

    before do
      stub_const("Dot::Agent::Sources::Pattern::TIMEOUT", 0.05)
      sources.install
    end

    it { expect(output).to include("up: a filter took too long to match") }
    it { expect { sources.complete!("install") }.to raise_error(Dot::Agent::Sources::Incomplete) }
  end

  describe "a leftover that is no longer a symlink" do
    before do
      sources.install
      FileUtils.rm_f(File.join(paths.skills, "alpha"))
      FileUtils.mkdir_p(File.join(paths.skills, "alpha"))
      write_yaml(local_config, "sources" => [source.merge("exclude_skills" => "/alpha/")])
      sources.install
    end

    it { expect(output).to include("skills/alpha is no longer installed by up but has changed, left alone") }
    it { expect(File.directory?(File.join(paths.skills, "alpha"))).to be(true) }
  end

  # Gone already is not "changed": there is nothing to leave alone.
  describe "a leftover somebody already removed" do
    before do
      sources.install
      FileUtils.rm_f(File.join(paths.skills, "alpha"))
      write_yaml(local_config, "sources" => [source.merge("exclude_skills" => "/alpha/")])
      sources.install
    end

    it { expect(output).not_to include("has changed") }
    it { expect(output).to include("skills/alpha: already gone") }
  end

  describe "a manifest entry whose directory is gone" do
    let(:manifest_file) { File.join(paths.staging, "manifest.json") }
    let(:ghost) { File.join(tmp, "gone", "ghost") }

    before do
      sources.install
      File.write(manifest_file, JSON.generate("paths" => JSON.parse(File.read(manifest_file))["paths"].merge(ghost => "up")))
    end

    it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /manifest/) }
  end

  describe "a manifest that is not JSON" do
    before do
      FileUtils.mkdir_p(paths.staging)
      File.write(File.join(paths.staging, "manifest.json"), "{")
    end

    it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /manifest/) }
  end

  describe "previewing the unlinking under a dry run" do
    before do
      sources.install
      write_yaml(local_config, "sources" => [source.merge("exclude_skills" => "/alpha/")])
      sources.install(dry_run: true)
    end

    it { expect(output).to include("skills/alpha: dropped by up") }
    it("does not unlink") { expect(installed_skills).to eq(%w[alpha beta gamma]) }
  end

  describe "a dry run before anything was cloned" do
    before { sources.install(dry_run: true) }

    it { expect(output).to include("up: cloning #{repo}").and include("not cloned yet") }
    it("writes nothing") { expect(File.exist?(paths.staging)).to be(false) }
  end

  describe "a second run" do
    before { 2.times { sources.install } }

    it("clones once") { expect(output.scan("up: cloning").size).to eq(1) }
    it { expect(installed_skills).to eq(%w[alpha beta gamma]) }
  end

  describe "a source whose repository cannot be cloned" do
    let(:repo) { File.join(tmp, "nowhere") }

    before { sources.install }

    it { expect(output).to include("up: git clone failed") }
    it { expect(installed_skills).to be_empty }
  end

  # git walks up from a `.git` it cannot use, so an unchecked pull would
  # fast-forward the repository the work directory sits in.
  describe "a checkout whose .git is damaged, under a home directory kept in git" do
    let(:checkout) { File.join(paths.work, ".sources", "up") }
    let(:home_upstream) { File.join(tmp, "dotfiles") }
    let(:home_log) { HermeticGit.git(home, "log", "--format=%s").lines(chomp: true) }

    before do
      sources.install
      FileUtils.mkdir_p(home_upstream)
      commit(home_upstream)
      git(home, "init", "-q", "-b", "main")
      git(home, "remote", "add", "origin", home_upstream)
      git(home, "pull", "-q", "origin", "main")
      git(home, "branch", "-q", "--set-upstream-to", "origin/main")
      HermeticGit.commit_all(home_upstream, "Newer dotfiles")
      FileUtils.rm_rf(File.join(checkout, ".git"))
      FileUtils.mkdir_p(File.join(checkout, ".git"))
    end

    describe "on refresh" do
      before { sources.refresh }

      it "leaves the home repository where it was, keeps what was installed", :aggregate_failures do
        expect(home_log).to eq(["seed"])
        expect(output).to match(/up: .*is not a git repository of its own.*`dota install --refetch`/)
        expect(installed_skills).to eq(%w[alpha beta gamma])
      end
    end

    it "says the same in a dry run" do
      sources.refresh(dry_run: true)
      expect(output).to include("is not a git repository of its own")
    end

    it("shows no commit of the home repository") { expect(sources.list).not_to include(HermeticGit.git(home, "rev-parse", "HEAD")[0, 8]) }

    it "is cloned again by --refetch" do
      sources.install(refetch: true)
      expect(HermeticGit.git(checkout, "log", "--format=%s")).to eq("seed\n")
    end
  end

  describe "a source whose address holds a password" do
    # curl refuses the space before it looks the host up, so nothing reaches the network.
    let(:repo) { "https://alan:s3 cret@git.example.invalid/up.git" }

    before { sources.install }

    it { expect(output).to include("up: cloning https://***@git.example.invalid/up.git", "up: git clone failed") }
    it { expect(output).not_to include("cret") }
    it { expect(sources.list).to include("https://***@git.example.invalid/up.git") }
    it { expect(sources.list).not_to include("cret") }
  end

  describe "--refetch" do
    before do
      sources.install
      FileUtils.touch(File.join(paths.staging, "up", "stale"))
      sources.install(refetch: true)
    end

    it("re-clones from scratch") { expect(File.exist?(File.join(paths.staging, "up", "stale"))).to be(false) }
    it { expect(installed_skills).to eq(%w[alpha beta gamma]) }
  end

  describe "a directory somebody else put in skills/" do
    before do
      FileUtils.mkdir_p(File.join(paths.skills, "alpha"))
      sources.install
    end

    it { expect(output).to include("alpha already exists and was not put there by dota") }
    it { expect(File.symlink?(File.join(paths.skills, "alpha"))).to be(false) }

    describe "when --refetch runs over it" do
      before { sources.install(refetch: true) }

      it("still leaves it alone") { expect(File.symlink?(File.join(paths.skills, "alpha"))).to be(false) }
      it { expect(File.directory?(File.join(paths.skills, "alpha"))).to be(true) }
    end
  end

  # A repository that files its skills as `<thing>/skills/SKILL.md` gives
  # every one of them the same basename, and the fan-out names a skill after
  # its directory. ahmedasmar/devops-claude-skills has six.
  describe "two skills that would install under one name" do
    let(:repo) { upstream(%w[alpha/skills beta/skills], under: "") }
    let(:source) { { "name" => "up", "type" => "skills", "repo" => repo } }

    before { sources.install }

    it("keeps the first") { expect(installed_skills).to eq(%w[skills]) }
    it { expect(output).to include("would install both").and include("alpha/skills").and include("beta/skills") }
  end

  describe "the gem's own skills" do
    before do
      write_yaml(local_config, "sources" => [source, { "name" => "mine", "type" => "skills", "bundled" => true }])
      write_skill(File.join(paths.skills_source, "mine"))
      sources.install
    end

    it { expect(installed_skills).to eq(%w[alpha beta gamma mine]) }
    it { expect(File.readlink(File.join(paths.skills, "mine"))).to eq(File.join(paths.skills_source, "mine")) }
  end

  describe "agent targeting" do
    let(:agents) { [{ "name" => "claude" }, { "name" => "codex" }] }
    let(:config) { { "agents" => agents, "sources" => [source] } }
    let(:skills) { %w[alpha] }

    before { sources.install(executables: false) }

    describe "when it is aimed at an agent this machine is configured for" do
      let(:source) { super().merge("agents" => ["claude"]) }

      it { expect(installed_skills).to eq(%w[alpha]) }
    end

    describe "when it is aimed at an agent that is neither installed nor listed" do
      let(:source) { super().merge("agents" => ["kiro"]) }

      it { expect(installed_skills).to be_empty }
      it { expect(output).to include("for kiro, none of which this machine has") }
    end

    describe "when exclude_agents leaves somebody who would read it" do
      let(:source) { super().merge("exclude_agents" => ["codex"]) }

      it { expect(installed_skills).to eq(%w[alpha]) }
    end

    describe "when exclude_agents names every agent there is" do
      let(:source) { super().merge("exclude_agents" => %w[claude codex]) }

      it { expect(output).to include("excluded from claude, codex") }
    end

    describe "when the targeting later excludes a source it installed" do
      before do
        write_yaml(local_config, "agents" => agents, "sources" => [source.merge("agents" => ["kiro"])])
        sources.install(executables: false)
      end

      it("takes back what it installed") { expect(installed_skills).to be_empty }
    end

    describe "when nothing declares any agents" do
      let(:config) { { "sources" => [source.merge("agents" => ["kiro"])] } }

      it("ignores targeting entirely") { expect(installed_skills).to eq(%w[alpha]) }
    end
  end

  # Every one of these is a typo whose quiet outcome looks enough like
  # success to go unnoticed, so the run stops before it writes anything.
  describe "a configuration it will not guess past" do
    describe "when a filter key has no pattern" do
      let(:source) { super().merge("include_skills" => nil) }

      it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /up: include_skills has no pattern/) }

      it "writes nothing" do
        expect { sources.install }.to raise_error(Dot::Agent::ConfigError)
        expect(File.directory?(paths.skills)).to be(false)
      end
    end

    describe "when a pattern does not compile" do
      let(:source) { super().merge("include_skills" => "/alpha(/") }

      it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /is not a valid regular expression/) }
    end

    describe "when the file is not YAML" do
      before { File.write(local_config, "sources: [\n") }

      it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, %r{\A~/\.config/dot-agent/profile/config/configuration\.yml: }) }
    end

    describe "when the file uses a YAML alias" do
      before { File.write(local_config, "sources:\n- &1\n  name: up\n  type: skills\n  repo: r\n- *1\n") }

      it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /[Aa]lias/) }
    end

    describe "when the top level is a list" do
      let(:config) { [source] }

      it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /the top level is a array/) }
    end
  end
end
