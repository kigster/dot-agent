# frozen_string_literal: true

RSpec.describe Dot::Agent::Publish::Summary do
  subject(:summary) { described_class.new(destination:, github:, files:, branch: "main", directory: "~/profile") }

  let(:destination) { "alan-turing/config" }
  let(:github) { true }
  let(:files) { 12 }

  its(:lines) { is_expected.to eq(["private GitHub repository alan-turing/config, created by dota", "12 files on branch main, from ~/profile"]) }
  its(:question) { is_expected.to eq("Create the private repository alan-turing/config and push?") }

  describe "with one file" do
    let(:files) { 1 }

    its(:lines) { is_expected.to include("1 file on branch main, from ~/profile") }
  end

  describe "with a remote" do
    let(:github) { false }
    let(:destination) { "git@git.example.com:alan/config.git" }

    its(:lines) { is_expected.to include("push to git@git.example.com:alan/config.git; dota creates nothing there") }
    its(:question) { is_expected.to eq("Push the profile to git@git.example.com:alan/config.git?") }
  end
end
