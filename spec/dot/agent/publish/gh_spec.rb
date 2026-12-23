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

  describe "#login" do
    let(:arguments) { ["api", "user", "--hostname", "github.com", "--jq", ".login"] }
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

  describe "#visibility" do
    subject(:visibility) { gh.visibility("alan-turing/x") }

    let(:arguments) { %w[repo view github.com/alan-turing/x --json visibility --jq .visibility] }
    let(:out) { "PRIVATE\n" }

    it { is_expected.to eq("PRIVATE") }

    ["GraphQL: Could not resolve to a Repository with the name 'alan-turing/x'.", "HTTP 404: Not Found (https://api.github.com/repos/alan-turing/x)"].each do |absent|
      describe "when gh says #{absent.inspect}" do
        let(:ok) { false }
        let(:err) { absent }

        it { is_expected.to be_nil }
      end
    end

    # Any other "not found" is no leave to create anything.
    ["HTTP 404: Not Found (https://api.github.com/user)", "error: host not found", "HTTP 401: Bad credentials"].each do |failure|
      describe "when gh says #{failure.inspect}" do
        let(:ok) { false }
        let(:out) { "" }
        let(:err) { failure }

        it { expect { visibility }.to raise_error(Dot::Agent::ConfigError, "cannot check whether alan-turing/x exists: #{failure}") }
      end
    end

    describe "when gh says nothing" do
      let(:out) { "" }

      it { expect { visibility }.to raise_error(Dot::Agent::ConfigError, /cannot check whether/) }
    end

    describe "when gh is not installed" do
      before { allow(command).to receive(:call).and_raise(Dot::Agent::Publish::Missing, "gh") }

      it { expect { visibility }.to raise_error(Dot::Agent::UsageError, %r{not installed: see https://cli\.github\.com, run `gh auth login`}) }
    end
  end

  describe "#create" do
    let(:arguments) { %w[repo create github.com/alan-turing/x --private] }

    it("asks for a private repository and nothing more") { expect(gh.create("alan-turing/x")).to be(answer) }
  end
end
