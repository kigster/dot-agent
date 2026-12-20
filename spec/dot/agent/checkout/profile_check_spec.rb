# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::Checkout::ProfileCheck do
  subject(:check) { described_class.new(paths:) }

  let(:root) { Dir.mktmpdir("dot-agent-profile-check") }
  let(:paths) { Dot::Agent::Paths.default(env: {}, home: root).with(profile: root) }
  let(:repository) { Dot::Agent::Checkout::Repository.new(location: "git@github.com:alan/profile") }

  after { FileUtils.rm_rf(root) }

  describe "for an empty directory" do
    its(:missing) { is_expected.to eq([".dot-agent.yml", "config/configuration.yml"]) }
  end

  describe "for a directory that has both files" do
    before do
      FileUtils.mkdir_p(File.join(root, "config"))
      FileUtils.touch([File.join(root, ".dot-agent.yml"), File.join(root, "config", "configuration.yml")])
    end

    its(:missing) { is_expected.to be_empty }

    it { expect { check.verify!(repository) }.not_to raise_error }
  end

  describe "for a directory with a folder where the marker belongs" do
    before { FileUtils.mkdir_p(File.join(root, ".dot-agent.yml")) }

    it { expect { check.verify!(repository) }.to raise_error(Dot::Agent::ConfigError, /has no \.dot-agent\.yml and no config/) }
  end
end
