# frozen_string_literal: true

require "tmpdir"
require_relative "profile_repository"

RSpec.describe Dot::Agent::Checkout::Git do
  subject(:clone) { described_class.new.clone(repository, into:) }

  let(:root) { Dir.mktmpdir("dot-agent-git") }
  let(:into) { File.join(root, "clone") }
  let(:repository) { Dot::Agent::Checkout::Repository.new(location:) }
  let(:location) { ProfileRepository.shared }

  after { FileUtils.rm_rf(root) }

  describe "with a repository that exists" do
    before { clone }

    it { expect(File.file?(File.join(into, ".dot-agent.yml"))).to be(true) }
  end

  describe "with a repository that does not exist" do
    let(:location) { File.join(root, "nowhere.git") }

    it { expect { clone }.to raise_error(Dot::Agent::ConfigError, /git clone of .*nowhere\.git failed \(exit 128\): fatal/) }
  end

  describe "with a password in the address" do
    let(:location) { "http://alan:s3cret@127.0.0.1:1/profile.git" }

    it { expect { clone }.to raise_error(Dot::Agent::ConfigError) { |error| expect(error.message).not_to include("s3cret") } }
  end

  describe "when git is not installed" do
    before { allow(Open3).to receive(:capture3).and_raise(Errno::ENOENT) }

    it { expect { clone }.to raise_error(Dot::Agent::ConfigError, /git is not on PATH/) }
  end
end
