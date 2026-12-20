# frozen_string_literal: true

RSpec.describe Dot::Agent::Publish::Plan do
  subject(:plan) { described_class.parse(name:, remote:) }

  let(:name) { "my-dot-agent-config" }
  let(:remote) { nil }

  describe "with a plain name" do
    its(:name) { is_expected.to eq("my-dot-agent-config") }
    its(:remote) { is_expected.to be_nil }
    its(:owner) { is_expected.to be_nil }
    it { is_expected.to be_github }
  end

  describe "with an owner" do
    let(:name) { "alan-turing/my.dot_agent-config" }

    its(:owner) { is_expected.to eq("alan-turing") }
  end

  describe "with a remote" do
    let(:remote) { "git@git.example.com:alan/config.git" }

    its(:remote) { is_expected.to have_attributes(location: remote) }
    it { is_expected.not_to be_github }
  end

  ["", "-leading", "a b", "a..b", "..", ".", "a/b/c", "/b", "a/", "a/-b", "ünï", "a\nb", "name;rm"].each do |bad|
    describe "with the name #{bad.inspect}" do
      let(:name) { bad }

      it { expect { plan }.to raise_error(Dot::Agent::UsageError, /is not a repository name/) }
    end
  end

  describe "with a remote and no name" do
    let(:name) { nil }
    let(:remote) { "git@git.example.com:alan/config.git" }

    it { expect { plan }.to raise_error(Dot::Agent::UsageError, /a remote needs a NAME/) }
  end

  describe "with a remote that carries credentials" do
    let(:remote) { "https://alan:s3cret@git.example.com/config.git" }

    it { expect { plan }.to raise_error(Dot::Agent::UsageError, /no credentials/) }
  end

  describe "with a remote that looks like an option" do
    let(:remote) { "--upload-pack=evil" }

    it { expect { plan }.to raise_error(Dot::Agent::UsageError, /as an option/) }
  end
end
