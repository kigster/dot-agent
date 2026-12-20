# frozen_string_literal: true

require_relative "../../../support/fake_gh"
require_relative "../checkout/profile_repository"

RSpec.describe Dot::Agent::Publish::Committer do
  subject(:committer) { described_class.new }

  include_context "with a fake gh"

  let(:directory) { File.join(root, "profile") }

  before do
    FileUtils.mkdir_p(directory)
    File.write(File.join(directory, "one.txt"), "1")
    File.write(File.join(directory, "two.txt"), "2")
    ProfileRepository.git(directory, "init", "--quiet", "--initial-branch=main")
  end

  describe "#identity!" do
    it { expect(committer.identity!).to be_nil }

    describe "when git has no name and email to commit as" do
      let(:identity) { false }

      it { expect { committer.identity! }.to raise_error(Dot::Agent::ConfigError, /git does not know who you are.*git config --global user\.name/m) }
    end
  end

  describe "#commit" do
    before { committer.commit(directory) }

    it { expect(committer.file_count(directory)).to eq(2) }
    it { expect(committer.branch(directory)).to eq("main") }
    it { expect(File.read(File.join(directory, ".git", "logs", "HEAD"))).to include("Start my dot-agent profile") }
  end

  describe "when git cannot commit" do
    let(:identity) { false }

    it { expect { committer.commit(directory) }.to raise_error(Dot::Agent::ConfigError, /git commit failed: /) }
  end

  describe "when git cannot stage" do
    it { expect { committer.commit(File.join(root, "nowhere")) }.to raise_error(Dot::Agent::ConfigError, /git add failed: /) }
  end
end
