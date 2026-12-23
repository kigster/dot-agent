# frozen_string_literal: true

require_relative "../../../support/fake_gh"
require_relative "../checkout/profile_repository"

RSpec.describe Dot::Agent::Publish::Contents do
  subject(:occupant) { described_class.new(paths:).read(Dot::Agent::Checkout.repository(bare)) }

  include_context "with a fake gh"

  let(:paths) { Dot::Agent::Paths.default(env: world_environment, home:) }
  let(:bare) { File.join(root, "remote.git") }
  let(:head) { "trunk" }
  let(:file) { "README.md" }
  let(:pushed) { ["trunk"] }
  let(:seed) { File.join(root, "seed") }

  before do
    ProfileRepository.git(root, "init", "--quiet", "--bare", "--initial-branch=#{head}", bare)
    ProfileRepository.git(root, "init", "--quiet", "--initial-branch=trunk", seed)
    File.write(File.join(seed, file), "text\n")
    ProfileRepository.git(seed, "add", "--all")
    ProfileRepository.git(seed, "commit", "--quiet", "-m", "One")
    ProfileRepository.git(seed, "tag", "v1")
    ProfileRepository.git(seed, "push", "--quiet", bare, *pushed) if pushed.any?
  end

  describe "of a blank repository" do
    let(:pushed) { [] }

    it { is_expected.to be_nil }
  end

  describe "of one that holds something else" do
    it { is_expected.to have_attributes(branch: "trunk", commit: match(/\A\h{40}\z/), problems: ["no .dot-agent.yml"], profile?: false) }
  end

  describe "of a profile" do
    let(:file) { ".dot-agent.yml" }

    it { is_expected.to be_profile }

    # A bare repository made by a git whose default branch is another.
    { ["trunk:main", "trunk:a"] => "main", ["trunk:b"] => "b" }.each do |branches, expected|
      describe "on #{expected}, when HEAD names a branch nobody pushed" do
        let(:head) { "master" }
        let(:pushed) { branches }

        it { is_expected.to have_attributes(branch: expected, profile?: true) }
      end
    end
  end

  describe "of one that holds a tag and no branch" do
    let(:pushed) { ["v1"] }

    it { is_expected.to have_attributes(branch: "main", commit: "", lease: "--force-with-lease=main:") }
    it { is_expected.not_to be_profile }
  end

  describe "of one that is not there" do
    before { FileUtils.rm_rf(bare) }

    it { expect { occupant }.to raise_error(Dot::Agent::Publish::Unreachable, /cannot read #{Regexp.escape(bare)}/) }
  end
end
