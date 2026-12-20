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

  # git runs in the profile directory, so a path it was given relative to the
  # directory the user typed it in would point somewhere else.
  describe "with a remote that is a path" do
    {
      "../work/backup.git" => File.expand_path("../work/backup.git"),
      "backup.git" => File.expand_path("backup.git"),
      "~/backups/profile.git" => File.expand_path("~/backups/profile.git"),
      "/srv/git/my profile.git" => "/srv/git/my profile.git",
      "~/with space/p.git" => File.expand_path("~/with space/p.git"),
      "./here/../there.git" => File.expand_path("there.git")
    }.each do |typed, absolute|
      describe typed.inspect do
        let(:remote) { typed }

        its("remote.location") { is_expected.to eq(absolute) }
        its("remote.display") { is_expected.to eq(absolute) }
      end
    end
  end

  describe "with a remote that is not a path" do
    [
      "git@git.example.com:alan/config.git", "git.example.com:alan/config.git", "https://git.example.com/alan/config.git",
      "ssh://git@git.example.com/alan/config.git", "file:///srv/git/config.git", "ext::ssh git.example.com %S config"
    ].each do |address|
      describe address.inspect do
        let(:remote) { address }

        its("remote.location") { is_expected.to eq(address) }
      end
    end
  end

  describe "with a name at GitHub's limits" do
    it { expect(described_class.parse(name: "a" * 100, remote: nil).name.length).to eq(100) }
    it { expect(described_class.parse(name: "#{"o" * 39}/#{"a" * 100}", remote: nil).owner.length).to eq(39) }
    it { expect { described_class.parse(name: "a" * 101, remote: nil) }.to raise_error(Dot::Agent::UsageError, /at most 100 characters/) }
    it { expect { described_class.parse(name: "#{"o" * 40}/x", remote: nil) }.to raise_error(Dot::Agent::UsageError, /39 for the owner/) }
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
