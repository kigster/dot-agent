# frozen_string_literal: true

require_relative "../checkout/profile_repository"

# What a person is told about a file whose text a new clone would not have.
RSpec.describe Dot::Agent::Removal::Losses do
  subject(:message) { described_class.new(git:, directory:, strays: [stray]).to_s }

  include_context "with a hermetic git"

  let(:directory) { File.join(root, "profile").tap { FileUtils.mkdir_p(it) } }
  let(:git) { Dot::Agent::ProfileGit.new(directory:, runner: Dot::Agent::Sources::Runner.new) }

  before do
    File.write(File.join(directory, "caf\u00e9.md"), "coffee\n")
    HermeticGit.git(directory, "init", "--quiet")
    HermeticGit.commit_all(directory)
  end

  { "the same name" => "caf\u00e9.md", "another case" => "CAF\u00c9.md", "accents spelled another way" => "cafe\u0301.md" }.each do |what, name|
    describe "a tracked file on disk under #{what}" do
      let(:stray) { name }

      it { is_expected.to include("is not the text that is committed") }
      it { is_expected.not_to include("git ignores") }
    end
  end

  describe "a file git does not track" do
    let(:stray) { ".env" }

    it { is_expected.to include("git ignores .env") }
  end
end
