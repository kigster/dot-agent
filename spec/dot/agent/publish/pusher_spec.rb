# frozen_string_literal: true

require_relative "../../../support/fake_gh"
require_relative "../checkout/profile_repository"

RSpec.describe Dot::Agent::Publish::Pusher do
  subject(:pusher) { described_class.new }

  include_context "with a fake gh"

  let(:directory) { File.join(root, "profile") }
  let(:bare) { File.join(root, "remote.git") }
  let(:remote) { Dot::Agent::Checkout.repository(bare) }

  before do
    FileUtils.mkdir_p(directory)
    File.write(File.join(directory, "one.txt"), "1")
    ProfileRepository.git(directory, "init", "--quiet", "--initial-branch=main")
    Dot::Agent::Publish::Committer.new.commit(directory)
    ProfileRepository.git(root, "init", "--quiet", "--bare", bare)
  end

  describe "#origin?" do
    it { expect(pusher).not_to be_origin(directory) }

    it "is true once origin is set" do
      ProfileRepository.git(directory, "remote", "add", "origin", bare)
      expect(pusher).to be_origin(directory)
    end
  end

  describe "#push" do
    subject(:result) { pusher.push(directory, remote) }

    it { is_expected.to be_success }
    it { result && expect(pusher).to(be_origin(directory)) }

    describe "when origin is already taken" do
      before { ProfileRepository.git(directory, "remote", "add", "origin", File.join(root, "other.git")) }

      it { is_expected.not_to be_success }
      its(:detail) { is_expected.to include("remote origin already exists") }
    end

    describe "when the remote does not exist" do
      let(:bare) { File.join(root, "nowhere.git") }
      let(:remote) { Dot::Agent::Checkout.repository(bare) }

      before { FileUtils.rm_rf(bare) }

      it { is_expected.not_to be_success }
    end
  end
end
