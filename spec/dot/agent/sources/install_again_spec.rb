# frozen_string_literal: true

require "json"
require_relative "sandbox"

# What a second run may take away from the first: nothing that is still wanted.
RSpec.describe Dot::Agent::Sources, "#install, again" do
  subject(:sources) { described_class.new(paths:, reporter:, runner:) }

  include_context "with a sources sandbox"

  let(:repo) { upstream(%w[alpha beta]) }
  let(:source) { { "name" => "up", "type" => "skills", "repo" => repo, "path" => "skills" } }
  let(:bundles) { { "name" => "market", "type" => "plugins", "repo" => marketplace(%w[one]), "path" => "plugins" } }
  let(:config) { { "sources" => [source, bundles] } }
  let(:manifest_file) { File.join(paths.staging, "manifest.json") }
  let(:all_skills) { %w[alpha beta one-skill] }

  # @return [Array<String>] what the record holds, as skills/name
  def recorded = JSON.parse(File.read(manifest_file))["paths"].keys.map { it.delete_prefix("#{File.realpath(paths.work)}/") }

  # @param names [Array<String>] what to take out of the record, as skills/name
  # @return [void]
  def forget(*names)
    record = JSON.parse(File.read(manifest_file))
    %w[paths fingerprints].each { |section| record[section].delete_if { |path, _| names.any? { path.end_with?("/#{it}") } } }
    File.write(manifest_file, JSON.generate(record))
  end

  # @return [void]
  def edit_plugin = File.write(File.join(paths.plugins, "one", "plugin.json"), '{"mine": true}')

  # The work directory does not exist before the first run, and does before the second.
  describe "when the home directory is a symlink" do
    let(:home) { File.join(tmp, "linked-home").tap { File.symlink(real_home, it) unless File.symlink?(it) } }
    let(:real_home) { File.join(tmp, "real-home").tap { FileUtils.mkdir_p(it) } }

    [1, 2, 3].each do |runs|
      describe "after #{runs} runs" do
        before { runs.times { sources.install } }

        it "records where things really are", :aggregate_failures do
          expect(installed_skills).to eq(all_skills)
          expect(installed_plugins).to eq(%w[one])
          expect(output).not_to match(/already exists|no longer installed/)
          expect(JSON.parse(File.read(manifest_file))["paths"].keys).to all(start_with(real_home))
        end
      end
    end

    # The record as a first run used to write it, with and without an edit made since.
    describe "with a record an earlier version spelled through the link" do
      before do
        sources.install
        paths.skills.then { |dir| Dir.children(dir).each { |name| respell(File.join(dir, name)) } }
        File.write(manifest_file, spelled_through_the_link)
        edit_plugin
        sources.install
      end

      it "knows the edited plugin", :aggregate_failures do
        expect(installed_skills).to eq(all_skills)
        expect(installed_plugins).to eq(%w[one])
        expect(output).not_to include("alpha already exists")
        expect(output).not_to include("no longer installed")
        expect(output).to include("one already exists and was changed after dota installed it; left alone")
      end

      # @return [String] the manifest as a first run used to write it
      def spelled_through_the_link
        record = JSON.parse(File.read(manifest_file).gsub(real_home, home))
        record["fingerprints"] = record["paths"].keys.to_h { [it, Dot::Agent::SafePath.fingerprint(it)] }
        JSON.generate(record)
      end

      # @param link [String] a skill link, pointed at the same place through the linked home
      # @return [void]
      def respell(link)
        target = File.readlink(link).sub(real_home, home)
        File.delete(link)
        File.symlink(target, link)
      end
    end
  end

  # Whatever makes a run take its own work for somebody else's, what the
  # configuration still asks for is not removed.
  describe "when a wanted skill cannot be placed" do
    let(:alpha) { File.join(paths.skills, "alpha") }

    before do
      sources.install
      File.delete(alpha)
      write_skill(alpha)
      sources.install
    end

    it "still knows whose it was", :aggregate_failures do
      expect(installed_skills).to eq(all_skills)
      expect(output).to include("alpha already exists and was changed after dota installed it; left alone")
      expect(output).not_to include("no longer installed")
      expect(JSON.parse(File.read(manifest_file))["paths"]).to include(alpha => "up")
    end
  end

  describe "when a plugin was edited since" do
    before do
      sources.install
      edit_plugin
      meanwhile
      sources.install
    end

    let(:meanwhile) { nil }

    it "keeps the edit, keeps the plugin's skills", :aggregate_failures do
      expect(File.read(File.join(paths.plugins, "one", "plugin.json"))).to eq('{"mine": true}')
      expect(installed_skills).to eq(all_skills)
    end

    describe "and a filter now drops one of its skills" do
      let(:meanwhile) { write_yaml(local_config, { "sources" => [source, bundles.merge("exclude_skills" => "/one-skill/")] }) }

      it { expect(installed_skills).to eq(%w[alpha beta]) }
      it { expect(installed_plugins).to eq(%w[one]) }
    end

    describe "and the work directory was moved and linked back" do
      let(:meanwhile) do
        File.rename(paths.work, File.join(tmp, "moved"))
        File.symlink(File.join(tmp, "moved"), paths.work)
      end

      it { expect(installed_skills).to eq(all_skills) }
      it { expect(output).not_to include("no longer installed") }
    end

    describe "and somebody put a plugin of their own there" do
      let(:meanwhile) { forget("plugins/one") }

      it("installs the skills of the source, not of theirs") do
        expect(File.readlink(File.join(paths.skills, "one-skill"))).to eq(File.join(paths.staging, "market", "plugins", "one", "skills", "one-skill"))
      end
    end

    describe "and its source leaves the configuration" do
      before do
        write_yaml(local_config, { "sources" => [source] })
        sources.install
      end

      it "checks the installed skills, installed plugins", :aggregate_failures do
        expect(installed_skills).to eq(%w[alpha beta])
        expect(installed_plugins).to eq(%w[one])
      end
    end
  end

  # Two installs through a linked home, before that was fixed, or a run killed
  # before it wrote its record: what dota placed is there, and not in the record.
  describe "when the record lost what is installed" do
    let(:upstream_changes) { nil }

    before do
      sources.install
      forget("plugins/one", "skills/one-skill", "skills/alpha")
      File.delete(File.join(paths.skills, "one-skill"))
      upstream_changes ? sources.refresh : sources.install
    end

    it "records it again", :aggregate_failures do
      expect(installed_skills).to eq(all_skills)
      expect(output).not_to include("already exists")
      expect(recorded).to include("plugins/one", "skills/one-skill", "skills/alpha")
    end

    describe "and the plugin has changed upstream since" do
      let(:upstream_changes) do
        File.write(File.join(tmp, "market", "plugins", "one", "new.md"), "new")
        HermeticGit.commit_all(File.join(tmp, "market"))
      end

      it "says how to get dota's copy, brings its skills back all the same", :aggregate_failures do
        expect(output).to include("one already exists and was not put there by dota; left alone. " \
                                  "To install dota's, move #{File.join(paths.plugins, "one")} aside and run it again")
        expect(installed_skills).to eq(all_skills)
      end
    end
  end

  describe "when the record lost a plugin whose source is gone from the configuration" do
    before do
      sources.install
      forget("plugins/one", "skills/one-skill")
      write_yaml(local_config, { "sources" => [source] })
      sources.install
    end

    it "checks the installed plugins", :aggregate_failures do
      expect(output).to include("plugins/one comes from no source, and dota has no record of making it; left alone. Delete #{File.join(paths.plugins, "one")}")
      expect(installed_plugins).to eq(%w[one])
      expect(output).not_to include("skills/alpha comes from no source")
    end
  end

  # Its files match the source, so only `.git` says that it is not dota's.
  describe "when a plugin's place holds a repository with work nobody pushed" do
    let(:plugin) { File.join(paths.plugins, "whole") }
    let(:whole) { upstream(%w[inner], name: "whole") }
    let(:source) { { "name" => "whole", "type" => "plugin", "repo" => whole } }
    let(:branches) { git(plugin, "branch", "--list", "mine") }

    # @return [void]
    def commit_elsewhere
      git(plugin, "checkout", "-q", "-b", "mine")
      File.write(File.join(plugin, "work.md"), "mine")
      HermeticGit.commit_all(plugin)
      git(plugin, "checkout", "-q", "-")
    end

    describe "which is a clone of their own" do
      before do
        FileUtils.mkdir_p(paths.plugins)
        git(tmp, "clone", "-q", whole, plugin)
        commit_elsewhere
        sources.install
      end

      it "keeps the work", :aggregate_failures do
        expect(branches).to include("mine")
        expect(output).to include("whole already exists and was not put there by dota")
      end
    end

    { "intact" => [[], "already exists and was changed after dota installed it"],
      "lost" => [["plugins/whole"], "already exists and was not put there by dota"] }.each do |record, (lost, reason)|
      describe "which they made in dota's copy, with the record #{record}" do
        before do
          sources.install
          git(plugin, "init", "-q")
          HermeticGit.commit_all(plugin)
          commit_elsewhere
          forget(*lost)
          sources.install
        end

        it "keeps the work", :aggregate_failures do
          expect(branches).to include("mine")
          expect(output).to include("whole #{reason}")
        end
      end
    end
  end

  # The work directory was a link when the record was made, and is a real directory now.
  describe "when the record names another directory" do
    before do
      sources.install
      File.write(manifest_file, File.read(manifest_file).gsub(paths.work, File.join(tmp, "elsewhere")))
    end

    it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /outside.*to start over, move #{Regexp.escape(paths.work)} aside and install again/) }

    describe "and the work directory is moved aside, as the message says" do
      before do
        File.rename(paths.work, File.join(tmp, "aside"))
        sources.install
      end

      it { expect(installed_skills).to eq(all_skills) }
    end
  end

  # `kill -9` runs no ensure: what was made and not yet recorded would be taken for somebody else's.
  describe "when an earlier run was killed" do
    let(:killer) { File.join(tmp, "killer").tap { |script| File.write(script, "#!/bin/sh\nkill -9 $PPID\n") && File.chmod(0o755, script) } }
    let(:deadly) { { "name" => "deadly", "type" => "command", "install" => killer } }
    let(:config) { { "sources" => [source, bundles, deadly] } }
    let(:first_run) { Process.wait2(fork { sources.install }).last }

    before { first_run }

    it { expect(first_run.termsig).to eq(9) }

    describe "and the next one runs through" do
      before do
        write_yaml(local_config, { "sources" => [source, bundles] })
        sources.install
      end

      it "checks the installed skills, installed plugins", :aggregate_failures do
        expect(installed_skills).to eq(all_skills)
        expect(installed_plugins).to eq(%w[one])
        expect(output).not_to match(/already exists|no longer installed/)
      end
    end
  end

  # Killed after the copy or the link was made, and before the record was written.
  describe "when what was placed was never recorded" do
    before do
      sources.install
      File.write(manifest_file, JSON.generate(JSON.parse(File.read(manifest_file)).slice("checkouts")))
      sources.install
    end

    it { expect(output).not_to include("already exists") }
    it("records it now") { expect(JSON.parse(File.read(manifest_file))["paths"].size).to eq(4) }
  end

  describe "when a clone failed, and somebody then put a directory where it would go" do
    let(:source) { super().merge("repo" => File.join(tmp, "nowhere")) }

    before do
      sources.install
      FileUtils.mkdir_p(File.join(paths.staging, "up"))
    end

    it { expect { sources.install }.to raise_error(Dot::Agent::ConfigError, /no record of making it/) }
  end
end
