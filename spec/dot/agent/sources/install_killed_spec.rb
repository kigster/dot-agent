# frozen_string_literal: true

require "json"
require_relative "../../../support/killed_at"
require_relative "sandbox"

# `kill -9` at each step of replacing a plugin, then another install: once
# normally, and once when the source cannot be fetched. Each time the plugin
# is there whole, the old one or the new one.
RSpec.describe Dot::Agent::Sources, "#install, killed" do
  subject(:sources) { described_class.new(paths:, reporter:, runner:) }

  include_context "with a sources sandbox"

  let(:market) { marketplace(%w[one]) }
  let(:bundle) { File.join(paths.plugins, "one") }
  let(:version) { JSON.parse(File.read(File.join(bundle, "plugin.json")))["version"] }
  let(:config) { { "sources" => [{ "name" => "market", "type" => "plugins", "repo" => market, "path" => "plugins" }] } }
  let(:manifest_file) { File.join(paths.staging, "manifest.json") }

  # @param version [Integer]
  # @return [void]
  def release(version)
    File.write(File.join(market, "plugins", "one", "plugin.json"), JSON.generate(version:))
    HermeticGit.commit_all(market)
  end

  # @param step [Symbol]
  # @return [Process::Status]
  def killed_at(step, **)
    Process.wait2(fork { KilledAt.arm(step) && sources.install(**) }).last
  end

  # @return [Array<String>] everything in the work directory's output folders, hidden names included
  def leftovers = [paths.skills, paths.plugins].flat_map { Dir.children(it) }.grep(/\A\./)

  %i[copying set_aside swapped deleting].each do |step|
    describe "while it replaced a plugin, at: #{step}" do
      before do
        release(1)
        sources.install
        release(2)
        raise "not killed at #{step}" unless killed_at(step).termsig == 9
      end

      describe "then run normally" do
        before { sources.install }

        it { expect(version).to eq(2) }
        it { expect(installed_skills).to eq(%w[one-skill]) }
        it { expect(leftovers).to be_empty }
        it { expect(output).not_to include("already exists") }
      end

      describe "then run with a newer release" do
        before do
          release(3)
          sources.install
        end

        it { expect(version).to eq(3) }
        it { expect(output).not_to include("already exists") }
      end

      describe "then run when the source cannot be fetched" do
        before do
          File.rename(market, "#{market}-gone")
          sources.install
        end

        it { expect(version).to eq(%i[copying set_aside].include?(step) ? 1 : 2) }
        it { expect(File).to exist(File.join(paths.skills, "one-skill", "SKILL.md")) }
        it { expect(leftovers).to be_empty }
      end
    end
  end

  describe "while it copied a plugin for the first time" do
    before do
      release(1)
      raise "not killed" unless killed_at(:copying).termsig == 9
    end

    it("leaves no plugin when the next fetch fails") do
      File.rename(market, "#{market}-gone")
      sources.install
      expect(children(paths.plugins)).to be_empty
    end

    it("installs it on the next run") do
      sources.install
      expect(version).to eq(1)
    end
  end

  describe "while --refetch replaced a clone" do
    before do
      release(1)
      sources.install
      raise "not killed" unless killed_at(:refetch_set_aside, refetch: true).termsig == 9

      File.rename(market, "#{market}-gone")
      sources.install
    end

    it("puts the clone back") { expect(File).to exist(File.join(paths.staging, "market", "plugins", "one", "plugin.json")) }
    it { expect(Dir.children(paths.staging)).to contain_exactly("market", "manifest.json") }
  end

  describe "while it removed a plugin its source no longer has" do
    before do
      release(1)
      sources.install
      write_yaml(local_config, { "sources" => [] })
      raise "not killed" unless killed_at(:deleting).termsig == 9

      sources.install
    end

    it { expect(Dir.children(paths.plugins)).to be_empty }
  end
end
