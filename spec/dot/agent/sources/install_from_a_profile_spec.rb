# frozen_string_literal: true

require "json"
require_relative "sandbox"

# What a profile changes about the sources build: its own resources read in
# place, its removals honoured, a fetch that cannot half-finish, and nothing
# outside the work directory reachable from a configuration or a checkout.
RSpec.describe Dot::Agent::Sources, "#install from a profile" do
  subject(:sources) { described_class.new(paths:, reporter:, runner:) }

  include_context "with a sources sandbox"

  let(:repo) { upstream(%w[alpha beta]) }
  let(:remote) { { "name" => "up", "type" => "skills", "repo" => repo, "path" => "skills" } }
  let(:mine) { { "name" => "mine", "type" => "skills", "local" => "src/skills" } }
  let(:config) { { "sources" => [remote, mine] } }
  let(:manifest_file) { File.join(paths.staging, "manifest.json") }

  # @return [Hash] the manifest as written
  def manifest = JSON.parse(File.read(manifest_file))

  # @param config [Hash]
  # @return [void]
  def reconfigure(config) = write_yaml(local_config, config)

  # @return [Exception, nil] what the install raised
  def attempt
    sources.install
    nil
  rescue Dot::Agent::ConfigError => e
    e
  end

  # @return [Array<String>] what a fetch left in staging besides the checkouts it published
  def scratch = Dir.children(paths.staging).grep(/\A\.fetch-|backup/)

  before { write_skill(File.join(paths.profile, "src", "skills", "notes")) }

  describe "a profile-local skill" do
    before { sources.install }

    it "records no checkout for it, copies nothing into staging", :aggregate_failures do
      expect(installed_skills).to eq(%w[alpha beta notes])
      expect(File.realpath(File.join(paths.skills, "notes"))).to eq(File.realpath(File.join(paths.profile, "src", "skills", "notes")))
      expect(manifest.fetch("checkouts").keys).to eq(%w[up])
      expect(File).not_to exist(File.join(paths.staging, "mine"))
    end
  end

  describe "a profile-local skill with the name of a remote one" do
    before do
      write_skill(File.join(paths.profile, "src", "skills", "alpha"))
      sources.install
    end

    it("installs the profile's") { expect(File.realpath(File.join(paths.skills, "alpha"))).to start_with(File.realpath(paths.profile)) }
    it { expect(output).to include("alpha: the profile's mine takes precedence over up") }
  end

  describe "a local source outside the profile's src/" do
    let(:mine) { super().merge("local" => "config") }

    it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /must be under the profile's src/) }
  end

  describe "a local source whose directory links out of the profile" do
    before do
      FileUtils.rm_rf(File.join(paths.profile, "src", "skills"))
      File.symlink(tmp, File.join(paths.profile, "src", "skills"))
    end

    it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /symbolic link/) }

    it("touches nothing") { expect { attempt }.not_to(change { File.exist?(paths.skills) }) }
  end

  describe "a source the profile removed" do
    before do
      sources.install
      reconfigure("sources" => [mine])
      sources.install
    end

    it "says 'up: no longer in the profile, removing .sources/up', checks the installed skills, manifest", :aggregate_failures do
      expect(installed_skills).to eq(%w[notes])
      expect(File).not_to exist(File.join(paths.staging, "up"))
      expect(manifest.fetch("checkouts")).to eq({})
      expect(output).to include("up: no longer in the profile, removing .sources/up")
    end
  end

  describe "a source the profile removed, under a dry run" do
    before do
      sources.install
      reconfigure("sources" => [mine])
      sources.install(dry_run: true)
    end

    it { expect(installed_skills).to eq(%w[alpha beta notes]) }
    it { expect(File).to exist(File.join(paths.staging, "up")) }
  end

  # Issue #60: a fetch that fails changes nothing that was working.
  describe "a refetch that fails" do
    before do
      sources.install
      FileUtils.mv(repo, "#{repo}-moved")
      sources.install(refetch: true)
    end

    it "keeps the links, keeps the checkout, leaves no scratch behind", :aggregate_failures do
      expect(installed_skills).to eq(%w[alpha beta notes])
      expect(File).to exist(File.join(paths.staging, "up", "skills", "alpha", "SKILL.md"))
      expect(scratch).to be_empty
      expect(output).to include("up: git clone failed")
    end
  end

  describe "a first fetch that fails" do
    let(:repo) { File.join(tmp, "nowhere") }

    before { sources.install }

    it { expect(File).not_to exist(File.join(paths.staging, "up")) }
    it { expect(scratch).to be_empty }
    it { expect(manifest.fetch("checkouts")).to eq({}) }
  end

  describe "a refetch that brings a new skill, of a source with no commit recorded" do
    before do
      sources.install
      File.delete(File.join(paths.profile, "config", "source-commits.csv"))
      write_skill(File.join(repo, "skills", "gamma"))
      commit(repo)
      sources.install(refetch: true)
    end

    it { expect(installed_skills).to eq(%w[alpha beta gamma notes]) }
    it { expect(scratch).to be_empty }
  end

  describe "a checkout holding a link out of itself" do
    before do
      sources.install
      File.symlink("/etc", File.join(paths.staging, "up", "skills", "escape"))
      sources.install
    end

    it { expect(output).to include("up: ").and include("outside").and include("nothing installed from it") }
    it("installs nothing through it") { expect(installed_skills).not_to include("escape") }
  end

  # A link back to its own folder or above passes a containment check and
  # sends the copy round in a loop. The profile's own is refused before
  # anything runs; a checkout's is skipped like any other bad link.
  [["its own folder", "."], ["the folder above", ".."]].each do |label, target|
    describe "a profile-local skill linking to #{label}" do
      before { File.symlink(target, File.join(paths.profile, "src", "skills", "notes", "loop")) }

      it { expect(attempt).to be_a(Dot::Agent::ConfigError).and have_attributes(message: /loop links to/) }
      it("installs nothing") { expect { attempt }.not_to(change { File.exist?(paths.skills) }) }
    end
  end

  describe "a checkout holding a link to its own folder" do
    before do
      sources.install
      File.symlink(".", File.join(paths.staging, "up", "skills", "alpha", "loop"))
      sources.install
    end

    it { expect(output).to include("a folder that holds it").and include("nothing installed from it") }
  end

  # A run stopped after it cloned a new source has still made that clone:
  # the record says so, or the next run refuses the clone as somebody else's.
  describe "a run interrupted after it fetched a new source" do
    let(:second) { { "name" => "two", "type" => "skills", "repo" => upstream(%w[gamma], name: "two"), "path" => "skills" } }

    before do
      sources.install
      reconfigure("sources" => [remote, second, mine])
      allow(Dot::Agent::Sources::Pruner).to receive(:new).and_wrap_original do |original, **options|
        original.call(**options).tap { allow(it).to receive(:prune).and_raise(Interrupt) }
      end
      begin
        sources.install
      rescue Interrupt
        nil
      end
      allow(Dot::Agent::Sources::Pruner).to receive(:new).and_call_original
    end

    it("lets the next run finish") { expect(attempt).to be_nil }

    it "installs the new source on the next run" do
      attempt
      expect(installed_skills).to eq(%w[alpha beta gamma notes])
    end
  end

  describe "a staging directory dota did not make" do
    before do
      sources.install
      FileUtils.mkdir_p(File.join(paths.staging, "other"))
      reconfigure("sources" => [remote, mine, { "name" => "other", "type" => "skills", "repo" => repo }])
    end

    it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /already there and dota has no record of making it/) }
  end

  # A directory in staging that the manifest does not vouch for is refused
  # whoever made it, and left exactly as it was; one `mv` is the way out.
  shared_examples "a refused staging directory" do
    let(:checkout_dir) { File.join(paths.staging, "up") }
    let(:contents) { Dir.glob("**/*", File::FNM_DOTMATCH, base: checkout_dir).sort }

    before do
      FileUtils.mkdir_p(checkout_dir)
      File.write(File.join(checkout_dir, "keep.txt"), "mine")
      manifest_state
    end

    it { expect(attempt&.message).to eq("#{checkout_dir} is already there and dota has no record of making it; move it aside") }
    it { expect { attempt }.not_to(change { contents }) }
    it { expect { attempt }.not_to(change { File.read(File.join(checkout_dir, "keep.txt")) }) }

    it "installs once the directory is moved aside" do
      FileUtils.mv(checkout_dir, "#{checkout_dir}.aside")
      sources.install
      expect(installed_skills).to eq(%w[alpha beta notes])
    end
  end

  describe "a staging directory and no manifest" do
    let(:manifest_state) { FileUtils.rm_f(manifest_file) }

    it_behaves_like "a refused staging directory"
  end

  describe "a staging directory and an empty manifest" do
    let(:manifest_state) { File.write(manifest_file, "{}") }

    it_behaves_like "a refused staging directory"
  end

  describe "a linked skill someone replaced after dota made it" do
    before do
      sources.install
      FileUtils.rm(File.join(paths.skills, "alpha"))
      File.symlink(File.join(tmp, "up", "skills", "beta"), File.join(paths.skills, "alpha"))
      sources.install
    end

    it { expect(output).to include("alpha already exists and was changed after dota installed it") }
    it { expect(File.readlink(File.join(paths.skills, "alpha"))).to eq(File.join(tmp, "up", "skills", "beta")) }
  end

  describe "a manifest naming a path outside skills/ and plugins/" do
    before do
      sources.install
      File.write(manifest_file, JSON.generate(manifest.merge("paths" => { File.join(tmp, "victim") => "up" })))
    end

    it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /manifest/) }
  end

  # A checkouts key is what retire_checkouts hands to rm_rf, so a tampered
  # one must stop the run before anything is removed.
  ["../victim", "a/../..", ""].each do |key|
    describe "a manifest recording the checkout #{key.inspect}" do
      # Where an rm_rf of that key would land.
      let(:keep) { File.join(File.expand_path(key, paths.staging), "keep") }

      before do
        sources.install
        FileUtils.mkdir_p(File.dirname(keep))
        File.write(keep, "mine\n")
        File.write(manifest_file, JSON.generate(manifest.merge("checkouts" => manifest["checkouts"].merge(key => true))))
      end

      it { expect(attempt).to be_a(Dot::Agent::ConfigError).and have_attributes(message: /not a relative path/) }

      it "removes nothing" do
        attempt
        expect(File.read(keep)).to eq("mine\n")
      end
    end
  end

  describe "a dropped checkout replaced by a link out of staging" do
    let(:keep) { File.join(tmp, "victim", "keep") }

    before do
      sources.install
      FileUtils.mkdir_p(File.dirname(keep))
      File.write(keep, "mine\n")
      FileUtils.rm_rf(File.join(paths.staging, "up"))
      File.symlink(File.dirname(keep), File.join(paths.staging, "up"))
      reconfigure("sources" => [mine])
    end

    it { expect(attempt).to be_a(Dot::Agent::ConfigError).and have_attributes(message: /symbolic link/) }

    it "removes nothing through it" do
      attempt
      expect(File.read(keep)).to eq("mine\n")
    end
  end

  describe "a manifest that is JSON but not a manifest" do
    before do
      FileUtils.mkdir_p(paths.staging)
      File.write(manifest_file, "[]")
    end

    it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /not a manifest dota wrote/) }
  end
end
