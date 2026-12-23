# frozen_string_literal: true

RSpec.describe Dot::Agent::Publish::Summary do
  subject(:summary) { described_class.new(destination:, action:, files:, branch: "main", directory: "~/profile") }

  let(:destination) { "alan-turing/config" }
  let(:action) { :create }
  let(:files) { 12 }

  its(:lines) { is_expected.to eq(["private GitHub repository alan-turing/config, created by dota", "12 files on branch main, from ~/profile"]) }

  describe "with one file" do
    let(:files) { 1 }

    its(:lines) { is_expected.to include("1 file on branch main, from ~/profile") }
  end

  describe "with a remote" do
    let(:action) { :push }
    let(:destination) { "git@git.example.com:alan/config.git" }

    its(:lines) { is_expected.to include("push to git@git.example.com:alan/config.git, which is blank") }

    describe "that is not blank" do
      let(:action) { :overwrite }

      its(:lines) { is_expected.to include("force push to git@git.example.com:alan/config.git, replacing what is there") }
    end
  end
end
