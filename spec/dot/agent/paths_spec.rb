# frozen_string_literal: true

require "fileutils"
require "tmpdir"

RSpec.describe Dot::Agent::Paths do
  subject(:paths) { described_class.default(env:, home:) }

  let(:home) { Dir.mktmpdir("paths-home-") }
  let(:env) { {} }

  after { FileUtils.rm_rf(home) }

  matcher :be_an_existing_file do
    match { File.file?(it) }
  end

  its(:work) { is_expected.to eq(File.join(home, ".local", "share", "dot-agent")) }
  its(:agents) { is_expected.to eq(File.join(home, ".agents")) }
  its(:claude) { is_expected.to eq(File.join(home, ".claude")) }
  its(:codex) { is_expected.to eq(File.join(home, ".codex")) }
  its(:config_home) { is_expected.to eq(File.join(home, ".config")) }
  its(:grok) { is_expected.to eq(File.join(home, ".grok")) }
  its(:pi_agent) { is_expected.to eq(File.join(home, ".pi", "agent")) }
  its(:hooks_record) { is_expected.to eq(File.join(paths.work, "hooks.json")) }
  its(:hooks_source) { is_expected.to end_with("resources/hooks") }
  its(:agents_md) { is_expected.to eq(File.join(home, ".agents", "AGENTS.md")) }
  its(:agents_md_source) { is_expected.to end_with("resources/config/AGENTS.md") }
  its(:staging) { is_expected.to eq(File.join(paths.work, ".sources")) }
  its(:skills) { is_expected.to eq(File.join(paths.work, "skills")) }
  its(:plugins) { is_expected.to eq(File.join(paths.work, "plugins")) }
  its(:skills_source) { is_expected.to end_with("resources/skills") }
  its(:example_config) { is_expected.to be_an_existing_file }
  its(:config_schema) { is_expected.to be_an_existing_file }
  its(:explanation) { is_expected.to be_an_existing_file }
  its(:merbmaid) { is_expected.to be_an_existing_file }
  its(:concept_diagrams) { is_expected.to end_with("resources/concept") }
  its(:config_file) { is_expected.to eq(File.join(paths.profile, "config", "configuration.yml")) }

  describe "when the environment overrides every directory" do
    let(:env) do
      { "DOT_AGENT_ROOT" => "/w", "AGENTS_DIR" => "/a", "CLAUDE_DIR" => "/c", "DOT_AGENT_RESOURCES" => "/r" }
    end

    its(:work) { is_expected.to eq("/w") }
    its(:agents) { is_expected.to eq("/a") }
    its(:claude) { is_expected.to eq("/c") }
    its(:resources) { is_expected.to eq("/r") }
  end

  { "DOT_AGENT_ROOT" => :work, "AGENTS_DIR" => :agents, "CLAUDE_DIR" => :claude, "DOT_AGENT_RESOURCES" => :resources }
    .each do |variable, member|
      describe "when #{variable} is empty" do
        let(:env) { { variable => "" } }

        its(member) { is_expected.to eq(described_class.default(env: {}, home:).public_send(member)) }
      end

      ["relative/dir", ".", "~/dir", " "].each do |value|
        describe "when #{variable} is #{value.inspect}" do
          let(:env) { { variable => value } }

          it { expect { paths }.to raise_error(Dot::Agent::UsageError, /\A\$#{variable} is #{Regexp.escape(value.inspect)}.*absolute path/) }
        end
      end
    end

  describe "when CODEX_HOME and XDG_CONFIG_HOME are set" do
    let(:env) { { "CODEX_HOME" => "/codex", "XDG_CONFIG_HOME" => "/xdg" } }

    its(:codex) { is_expected.to eq("/codex") }
    its(:config_home) { is_expected.to eq("/xdg") }
  end

  describe "when GROK_HOME and PI_CODING_AGENT_DIR are set" do
    let(:env) { { "GROK_HOME" => "/grok", "PI_CODING_AGENT_DIR" => "/pi" } }

    its(:grok) { is_expected.to eq("/grok") }
    its(:pi_agent) { is_expected.to eq("/pi") }
  end

  # The XDG spec says an empty or relative XDG_CONFIG_HOME is to be ignored.
  describe "when CODEX_HOME and XDG_CONFIG_HOME are empty or relative" do
    let(:env) { { "CODEX_HOME" => "", "XDG_CONFIG_HOME" => "relative/config" } }

    its(:codex) { is_expected.to eq(File.join(home, ".codex")) }
    its(:config_home) { is_expected.to eq(File.join(home, ".config")) }
  end

  describe "when built without the agent homes" do
    subject { described_class.new(resources: "/r", work: "/w", agents: "/a", claude: "/c", home: "/home/alan") }

    its(:codex) { is_expected.to eq("/home/alan/.codex") }
    its(:config_home) { is_expected.to eq("/home/alan/.config") }
  end

  describe "the profile" do
    its(:profile) { is_expected.to eq(File.join(home, ".config", "dot-agent", "profile")) }
    its(:marker) { is_expected.to eq(File.join(paths.profile, ".dot-agent.yml")) }
    its(:additions) { is_expected.to eq(File.join(paths.profile, "config", "AGENTS.md")) }
    its(:context) { is_expected.to eq(File.join(paths.profile, "context")) }
    its(:profile_template) { is_expected.to end_with("resources/profile") }
    its(:default_profile?) { is_expected.to be(true) }

    describe "when XDG_CONFIG_HOME moves it" do
      let(:env) { { "XDG_CONFIG_HOME" => "/xdg" } }

      its(:profile) { is_expected.to eq("/xdg/dot-agent/profile") }
    end

    describe "when it is somewhere else" do
      subject(:paths) { described_class.default(env:, home:).with(profile: "/elsewhere") }

      its(:default_profile?) { is_expected.to be(false) }
    end
  end
end
