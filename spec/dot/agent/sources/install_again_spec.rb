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

  # The work directory does not exist before the first run, and does before the second.
  describe "when the home directory is a symlink" do
    let(:home) { File.join(tmp, "linked-home").tap { File.symlink(real_home, it) unless File.symlink?(it) } }
    let(:real_home) { File.join(tmp, "real-home").tap { FileUtils.mkdir_p(it) } }

    [1, 2, 3].each do |runs|
      describe "after #{runs} runs" do
        before { runs.times { sources.install } }

        it { expect(installed_skills).to eq(all_skills) }
        it { expect(installed_plugins).to eq(%w[one]) }
        it { expect(output).not_to match(/already exists|no longer installed/) }
        it("records where things really are") { expect(JSON.parse(File.read(manifest_file))["paths"].keys).to all(start_with(real_home)) }
      end
    end

    describe "with a record an earlier version spelled through the link" do
      before do
        sources.install
        paths.skills.then { |dir| Dir.children(dir).each { |name| respell(File.join(dir, name)) } }
        File.write(manifest_file, spelled_through_the_link)
        sources.install
      end

      it { expect(installed_skills).to eq(all_skills) }
      it { expect(installed_plugins).to eq(%w[one]) }
      it { expect(output).not_to match(/already exists|no longer installed/) }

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
    before do
      sources.install
      File.write(manifest_file, JSON.generate(moved_record))
      sources.install
    end

    # @return [Hash] a record in which nothing is as this installer left it, apart from its paths
    def moved_record
      JSON.parse(File.read(manifest_file)).tap { |record| record["fingerprints"].transform_values! { "link:/elsewhere" } }
    end

    it { expect(installed_skills).to eq(all_skills) }
    it { expect(output).to include("alpha already exists and was changed after dota installed it; left alone") }
    it { expect(output).not_to include("no longer installed") }
    it("still knows whose it is") { expect(JSON.parse(File.read(manifest_file))["paths"].values).to include("up") }
  end

  describe "when a plugin was edited since" do
    before do
      sources.install
      File.write(File.join(paths.plugins, "one", "plugin.json"), '{"mine": true}')
      sources.install
    end

    it("keeps the edit") { expect(File.read(File.join(paths.plugins, "one", "plugin.json"))).to eq('{"mine": true}') }
    it("keeps the plugin's skills") { expect(installed_skills).to eq(all_skills) }

    describe "and its source leaves the configuration" do
      before do
        write_yaml(local_config, { "sources" => [source] })
        sources.install
      end

      it { expect(installed_skills).to eq(%w[alpha beta]) }
      it { expect(installed_plugins).to eq(%w[one]) }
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

      it { expect(installed_skills).to eq(all_skills) }
      it { expect(installed_plugins).to eq(%w[one]) }
      it { expect(output).not_to match(/already exists|no longer installed/) }
    end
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
