# frozen_string_literal: true

RSpec.describe Dot::Agent::Publish::Gh do
  subject(:gh) { described_class.new(command:) }

  let(:command) { instance_double(Dot::Agent::Publish::Command) }
  let(:succeeded) { instance_double(Process::Status, success?: true) }
  let(:failed) { instance_double(Process::Status, success?: false) }
  let(:out) { "" }
  let(:err) { "" }
  let(:answer) { Dot::Agent::Publish::Result.new(status: ok ? succeeded : failed, out:, err:) }
  let(:ok) { true }
  let(:arguments) { [] }

  before { allow(command).to receive(:call).with("gh", *arguments).and_return(answer) }

  describe "#signed_in!" do
    let(:arguments) { %w[auth status] }

    it { expect(gh.signed_in!).to be_nil }

    describe "when gh is signed out" do
      let(:ok) { false }

      let(:err) { "You are not logged into any GitHub hosts." }

      it { expect { gh.signed_in! }.to raise_error(Dot::Agent::UsageError, /not signed in to GitHub \(You are not logged into any GitHub hosts\.\); run `gh auth login`/) }
    end

    describe "when gh is not installed" do
      before { allow(command).to receive(:call).and_raise(Dot::Agent::Publish::Missing, "gh") }

      it { expect { gh.signed_in! }.to raise_error(Dot::Agent::UsageError, %r{not installed: see https://cli\.github\.com, run `gh auth login`}) }
    end
  end

  describe "#login" do
    let(:arguments) { ["api", "user", "--jq", ".login"] }
    let(:out) { "alan-turing\n" }

    its(:login) { is_expected.to eq("alan-turing") }

    describe "with an empty answer" do
      let(:out) { "\n" }

      it { expect { gh.login }.to raise_error(Dot::Agent::ConfigError, /cannot read your GitHub login/) }
    end

    describe "when gh fails" do
      let(:ok) { false }
      let(:err) { "HTTP 401" }

      it { expect { gh.login }.to raise_error(Dot::Agent::ConfigError, /HTTP 401/) }
    end
  end

  describe "#exists?" do
    let(:arguments) { ["repo", "view", "alan-turing/x", "--json", "url"] }

    it { expect(gh).to exist("alan-turing/x") }

    describe "when gh says it is not found" do
      let(:ok) { false }
      let(:err) { "GraphQL: Could not resolve to a Repository with the name 'alan-turing/x'." }

      it { expect(gh).not_to exist("alan-turing/x") }
    end

    describe "on an HTTP 404 for the repository" do
      let(:ok) { false }
      let(:err) { "HTTP 404: Not Found (https://api.github.com/repos/alan-turing/x)" }

      it { expect(gh).not_to exist("alan-turing/x") }
    end

    describe "on any other not found, which is no leave to create anything" do
      let(:ok) { false }
      let(:err) { "HTTP 404: Not Found (https://api.github.com/user)" }

      it { expect { gh.exists?("alan-turing/x") }.to raise_error(Dot::Agent::ConfigError, /cannot check whether/) }
    end

    describe "on a host gh cannot find" do
      let(:ok) { false }
      let(:err) { "error: host not found" }

      it { expect { gh.exists?("alan-turing/x") }.to raise_error(Dot::Agent::ConfigError, /host not found/) }
    end

    describe "on any other failure" do
      let(:ok) { false }
      let(:err) { "dial tcp: lookup api.github.com: no such host" }

      it { expect { gh.exists?("alan-turing/x") }.to raise_error(Dot::Agent::ConfigError, %r{cannot check whether alan-turing/x exists: dial tcp}) }
    end
  end

  describe "#create_arguments" do
    subject(:arguments) { gh.create_arguments("alan-turing/x", "/tmp/profile") }

    it { is_expected.to eq(["repo", "create", "alan-turing/x", "--private", "--source", "/tmp/profile", "--remote", "origin", "--push"]) }
    it { is_expected.not_to include("--public", "--internal") }
  end

  describe "#create" do
    let(:arguments) { ["repo", "create", "alan-turing/x", "--private", "--source", "/tmp/profile", "--remote", "origin", "--push"] }

    it { expect(gh.create("alan-turing/x", "/tmp/profile")).to be_success }
  end

  describe "#url" do
    let(:arguments) { ["repo", "view", "a/b", "--json", "url", "--jq", ".url"] }
    let(:out) { "https://github.com/a/b\n" }

    it { expect(gh.url("a/b")).to eq("https://github.com/a/b") }

    describe "when gh fails" do
      let(:ok) { false }

      it { expect(gh.url("a/b")).to be_nil }
    end

    describe "when gh prints nothing" do
      let(:out) { "\n" }

      it { expect(gh.url("a/b")).to be_nil }
    end
  end
end
