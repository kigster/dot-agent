# frozen_string_literal: true

require "json"
require_relative "../../../support/killed_at"
require_relative "sandbox"

# `kill -9` at each step of replacing a plugin, then another refresh: once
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
  def killed_at(step, **options)
    Process.wait2(fork { KilledAt.arm(step, paths.plugins) && (options[:refetch] ? sources.install(**options) : sources.refresh) }).last
  end

  # @return [Array<String>] everything in the work directory's output folders, hidden names included
  def leftovers = [paths.skills, paths.plugins].flat_map { Dir.children(it) }.grep(/\A\./)

  %i[copying set_aside swapped deleting].each do |step|
    describe "while it replaced a plugin, at: #{step}" do
      before do
        release(1)
        sources.refresh
        release(2)
        raise "not killed at #{step}" unless killed_at(step).termsig == 9
      end

      describe "then run normally" do
        before { sources.refresh }

        it "checks the version, installed skills, leftovers", :aggregate_failures do
          expect(version).to eq(2)
          expect(installed_skills).to eq(%w[one-skill])
          expect(leftovers).to be_empty
          expect(output).not_to include("already exists")
        end
      end

      # The killed run had not recorded the release it was bringing.
      describe "then run at the recorded commit" do
        before { sources.install }

        it "checks the version, leftovers", :aggregate_failures do
          expect(version).to eq(1)
          expect(leftovers).to be_empty
        end
      end

      describe "then run with a newer release" do
        before do
          release(3)
          sources.refresh
        end

        it "checks the version", :aggregate_failures do
          expect(version).to eq(3)
          expect(output).not_to include("already exists")
        end
      end

      describe "then run when the source cannot be fetched" do
        before do
          File.rename(market, "#{market}-gone")
          sources.refresh
        end

        it "checks the version, leftovers, checks the files", :aggregate_failures do
          expect(version).to eq(%i[copying set_aside].include?(step) ? 1 : 2)
          expect(File).to exist(File.join(paths.skills, "one-skill", "SKILL.md"))
          expect(leftovers).to be_empty
        end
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
      sources.refresh
      expect(children(paths.plugins)).to be_empty
    end

    it("installs it on the next run") do
      sources.refresh
      expect(version).to eq(1)
    end
  end

  describe "while --refetch replaced a clone" do
    before do
      release(1)
      sources.refresh
      raise "not killed" unless killed_at(:refetch_set_aside, refetch: true).termsig == 9

      File.rename(market, "#{market}-gone")
      sources.refresh
    end

    it("puts the clone back") { expect(File).to exist(File.join(paths.staging, "market", "plugins", "one", "plugin.json")) }
    it { expect(Dir.children(paths.staging)).to contain_exactly("market", "manifest.json") }
  end

  describe "while it removed a plugin its source no longer has" do
    before do
      release(1)
      sources.refresh
      write_yaml(local_config, { "sources" => [] })
      raise "not killed" unless killed_at(:deleting).termsig == 9

      sources.refresh
    end

    it { expect(Dir.children(paths.plugins)).to be_empty }
  end

  # The same steps in ~/.agents, where the copy step replaces what the
  # sources build put into the work directory.
  describe "and the copy into ~/.agents" do
    let(:copied) { File.join(paths.agents, "plugins", "one") }
    let(:copied_version) { JSON.parse(File.read(File.join(copied, "plugin.json")))["version"] }
    let(:hidden) { Dir.children(File.join(paths.agents, "plugins")).grep(/\A\./) }

    # As `refresh` copies: `install` leaves an installed plugin as it is.
    #
    # @return [void]
    def install_and_copy
      sources.refresh
      Dot::Agent::Copier.new(paths: paths.with(resources: Dot::Agent::Paths.default.resources), reporter:, update: true, held: sources.held).call
    end

    # @param step [Symbol]
    # @return [void]
    def killed_copy_at(step)
      status = Process.wait2(fork { KilledAt.arm(step, File.join(paths.agents, "plugins")) && install_and_copy }).last
      raise "not killed at #{step}" unless status.termsig == 9
    end

    %i[copying set_aside swapped deleting].product([2, 3]).each do |step, latest|
      describe "killed at #{step} of release 2, then run with release #{latest}" do
        before do
          release(1)
          install_and_copy
          release(2)
          killed_copy_at(step)
          release(latest) unless latest == 2
          install_and_copy
        end

        it "checks the copied version, hidden", :aggregate_failures do
          expect(copied_version).to eq(latest)
          expect(hidden).to be_empty
          expect(output).not_to include("not as dot-agent left it")
        end
      end
    end

    it "follows a newer release after a kill while it was copied for the first time" do
      release(1)
      killed_copy_at(:swapped)
      release(2)
      install_and_copy
      expect(copied_version).to eq(2)
    end

    it "keeps an edit made after the kill" do
      release(1)
      killed_copy_at(:swapped)
      File.write(File.join(copied, "plugin.json"), JSON.generate(version: "mine"))
      install_and_copy
      expect(copied_version).to eq("mine")
    end

    # Another process has the killed run's id now, so its copy is not put
    # back, and the source cannot supply a new one.
    describe "when the work directory lacks a plugin whose source fails" do
      before do
        release(1)
        install_and_copy
        File.rename(bundle, File.join(paths.plugins, ".one.dot-agent-#{Process.ppid}-replaced"))
        File.rename(market, "#{market}-gone")
        install_and_copy
      end

      it "says 'plugins/one: its source could not supply it in this run', checks the copied version", :aggregate_failures do
        expect(copied_version).to eq(1)
        expect(output).not_to include("the profile no longer installs it")
        expect(output).to include("plugins/one: its source could not supply it in this run; what was installed before stays")
      end

      it "follows the source again once it is back" do
        File.rename("#{market}-gone", market)
        release(2)
        install_and_copy
        expect(copied_version).to eq(2)
      end
    end
  end
end
