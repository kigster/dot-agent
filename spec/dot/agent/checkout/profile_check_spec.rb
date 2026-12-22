# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::Checkout::ProfileCheck do
  subject(:check) { described_class.new(paths:) }

  let(:root) { Dir.mktmpdir("dot-agent-profile-check") }
  let(:paths) { Dot::Agent::Paths.default(env: {}, home: root).with(profile: root) }
  let(:repository) { Dot::Agent::Checkout::Repository.new(location: "git@github.com:alan/profile") }

  after { FileUtils.rm_rf(root) }

  describe "for an empty directory" do
    its(:problems) { is_expected.to eq(["no .dot-agent.yml", "no config/configuration.yml"]) }
  end

  describe "for a directory that has both files" do
    before do
      FileUtils.mkdir_p(File.join(root, "config"))
      FileUtils.touch([File.join(root, ".dot-agent.yml"), File.join(root, "config", "configuration.yml")])
    end

    its(:problems) { is_expected.to be_empty }

    it { expect { check.verify!(repository) }.not_to raise_error }
  end

  describe "for a directory with a folder where the marker belongs" do
    before { FileUtils.mkdir_p(File.join(root, ".dot-agent.yml")) }

    its(:problems) { is_expected.to eq([".dot-agent.yml that is not a regular file", "no config/configuration.yml"]) }
  end

  describe "for a directory whose config folder is a symbolic link" do
    let(:outside) { Dir.mktmpdir("dot-agent-outside") }

    before do
      FileUtils.touch([File.join(root, ".dot-agent.yml"), File.join(outside, "configuration.yml")])
      File.symlink(outside, File.join(root, "config"))
    end

    after { FileUtils.rm_rf(outside) }

    its(:problems) { is_expected.to eq(["config as a symbolic link"]) }
  end

  describe "for a directory whose files are symbolic links" do
    before do
      FileUtils.mkdir_p(File.join(root, "config"))
      File.symlink(File.join(root, "elsewhere"), File.join(root, ".dot-agent.yml"))
      File.symlink(__FILE__, File.join(root, "config", "configuration.yml"))
      FileUtils.touch(File.join(root, "elsewhere"))
    end

    its(:problems) { is_expected.to eq([".dot-agent.yml as a symbolic link", "config/configuration.yml as a symbolic link"]) }

    it { expect { check.verify!(repository) }.to raise_error(Dot::Agent::ConfigError, %r{has \.dot-agent\.yml as a symbolic link and config/configuration\.yml as a symbolic link\.}) }
  end
end
