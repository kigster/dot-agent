# frozen_string_literal: true

require_relative "sandbox"

# Finding the profile, and refusing everything that is not one, before any
# installer runs or anything is written.
RSpec.describe Dot::Agent::Sources::ConfigurationFile do
  subject(:file) { described_class.new(paths:, reporter:, runner:) }

  include_context "with a sources sandbox"

  # @return [String, nil] what load refused with, or nil when it did not
  def refusal
    file.load
    nil
  rescue Dot::Agent::ConfigError => e
    e.message
  end

  # @return [Array<String>] every path under the sandbox, to prove nothing was written
  def tree = Dir.glob("**/*", File::FNM_DOTMATCH, base: tmp).reject { it.end_with?("output.log") }.sort

  describe "a valid profile" do
    let(:config) { { "sources" => [] } }

    its(:path) { is_expected.to eq(File.join(home, ".config", "dot-agent", "profile", "config", "configuration.yml")) }
    its(:load) { is_expected.to be_a(Dot::Agent::Sources::Configuration) }
    its(:modified?) { is_expected.to be(false) }

    describe "under $XDG_CONFIG_HOME" do
      let(:paths) do
        super().with(config_home: File.join(tmp, "xdg"), profile: File.join(tmp, "xdg", "dot-agent", "profile"))
      end

      its(:label) { is_expected.to eq("#{tmp}/xdg/dot-agent/profile/config/configuration.yml") }
      its(:load) { is_expected.to be_a(Dot::Agent::Sources::Configuration) }
    end

    describe "reached through a symlink" do
      let(:config) { nil }
      let(:real) { File.join(home, ".config", "dot-agent", "profile") }
      let(:paths) { super().with(profile: File.join(tmp, "linked-profile")) }

      before do
        write_yaml(File.join(real, ".dot-agent.yml"), described_class::MARKER)
        write_yaml(File.join(real, "config", "configuration.yml"), "sources" => [])
        File.symlink(real, paths.profile)
      end

      its(:load) { is_expected.to be_a(Dot::Agent::Sources::Configuration) }
    end

    describe "whose configuration is a symlink" do
      before do
        File.rename(local_config, File.join(tmp, "elsewhere.yml"))
        File.symlink(File.join(tmp, "elsewhere.yml"), local_config)
      end

      it { expect(refusal).to include('configuration.yml is a symbolic link') }
    end

    describe "whose context links outside it" do
      before do
        FileUtils.mkdir_p(File.join(paths.profile, "context"))
        File.symlink("/etc", File.join(paths.profile, "context", "escape"))
      end

      it { expect(refusal).to include('links to /etc, outside') }
    end

    describe "whose configuration is not YAML" do
      before { File.write(local_config, "sources: [\n") }

      it { expect(refusal).to start_with("~/.config/dot-agent/profile/config/configuration.yml: ") }
    end
  end

  describe "a profile under git" do
    let(:config) { { "sources" => [] } }

    before { commit(paths.profile) }

    its(:modified?) { is_expected.to be(false) }

    describe "with an uncommitted edit to its configuration" do
      before { write_yaml(local_config, "sources" => [], "agents" => []) }

      its(:modified?) { is_expected.to be(true) }
      its(:load) { is_expected.to be_a(Dot::Agent::Sources::Configuration) }
    end

    describe "with an uncommitted edit elsewhere" do
      before { File.write(File.join(paths.profile, "README.md"), "mine\n") }

      its(:modified?) { is_expected.to be(false) }
    end
  end

  describe "a directory without the marker" do
    let(:config) { { "sources" => [] } }

    before { File.delete(paths.marker) }

    it { expect(refusal).to include('is not a dot-agent profile') }
  end

  describe "a marker that says something else" do
    let(:config) { { "sources" => [] } }

    before { write_yaml(paths.marker, "schema_version" => 2, "type" => "personal-profile") }

    it { expect(refusal).to include('is not a dot-agent profile') }
  end

  describe "a marker that is not YAML" do
    let(:config) { { "sources" => [] } }

    before { File.write(paths.marker, "[\n") }

    it { expect(refusal).to include('.dot-agent.yml is not YAML') }
  end

  describe "a profile with no configuration in it" do
    let(:config) { { "sources" => [] } }

    before { File.delete(local_config) }

    it { expect(refusal).to match(%r{no configuration at .*needs config/configuration\.yml: restore it from git, or write one starting from `dota examples`}) }
  end

  describe "no profile" do
    it { expect(refusal).to eq("no profile at ~/.config/dot-agent/profile; run `dota generate NAME` to create it as your private GitHub repository NAME, `dota configure` to write its configuration, commit that, then `dota install`; or `dota checkout REPO` to fetch the profile you already have") }

    it "writes nothing" do
      expect { refusal }.not_to(change { tree })
    end
  end
end
