# frozen_string_literal: true

require "open3"
require "stringio"
require "tty-prompt"
require_relative "../../support/fake_gh"
require_relative "checkout/profile_repository"

# The whole publication through its facade, with a person's answer injected
# through the prompt it takes, the real generator, real git, and a fake gh.
RSpec.describe Dot::Agent::Publish do
  subject(:publish) do
    described_class.call(name:, remote:, paths:, reporter:, prompt:, yes: false) do
      Dot::Agent::Generator.new(paths:, reporter:, prompt: nil).call(flow: "minimal", announce: false)
    end
  end

  include_context "with a fake gh"

  let(:paths) { Dot::Agent::Paths.default(env: world_environment, home:) }
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:name) { "my-dot-agent-config" }
  let(:remote) { nil }
  let(:answer) { true }
  let(:prompt) { instance_double(TTY::Prompt, yes?: answer) }
  let(:gh_calls) { FakeGh.calls(state) }
  let(:log) { Open3.capture2e(ProfileRepository::GIT, "-C", profile, "log", "--format=%s").first }

  describe "answering yes" do
    before { publish }

    it { expect(prompt).to have_received(:yes?).with("Create the private repository alan-turing/my-dot-agent-config and push?", default: false) }
    it { expect(gh_calls).to include(%r{\Arepo create alan-turing/my-dot-agent-config --private }) }
    it { expect(Open3.capture2e(ProfileRepository::GIT, "-C", remote_repository, "log", "--format=%s", "main").first).to eq("Start my dot-agent profile\n") }
    it { expect(err.string).to include("published the profile to alan-turing/my-dot-agent-config (private)") }
  end

  describe "answering no" do
    let(:answer) { false }

    it { expect { publish }.to raise_error(Dot::Agent::Publish::Declined, %r{not published: the profile stays in .*, committed\. To publish it later: gh repo create alan-turing/my-dot-agent-config}) }

    it { expect { publish }.to raise_error(Dot::Agent::Publish::Declined) { |error| expect(error.exit_code).to eq(1) } }

    it "keeps the commit and creates nothing" do
      expect { publish }.to raise_error(Dot::Agent::Publish::Declined)
      expect([log, gh_calls.grep(/repo create/)]).to eq(["Start my dot-agent profile\n", []])
    end
  end

  describe "when the owner is interrupted at the question" do
    let(:prompt) { instance_double(TTY::Prompt).tap { |asked| allow(asked).to receive(:yes?).and_raise(Interrupt) } }

    let(:message) do
      publish
    rescue Dot::Agent::Interrupted => e
      e.message
    end

    it { expect(message).to include("interrupted; the profile is committed in", "run `gh repo create alan-turing/my-dot-agent-config --private") }
    it { expect(message).to include(%(git -C #{profile} remote add origin "$(gh repo view alan-turing/my-dot-agent-config --json url --jq .url)"), "(skip it if origin is set)") }
    it { expect { publish }.to raise_error(Dot::Agent::Interrupted) { |error| expect(error.exit_code).to eq(130) } }

    it("keeps the commit") do
      expect { publish }.to raise_error(Dot::Agent::Interrupted)
      expect(log).to eq("Start my dot-agent profile\n")
    end
  end

  describe "when the owner is interrupted at the question of a push to a remote" do
    let(:remote) { File.join(root, "backup.git") }
    let(:prompt) { instance_double(TTY::Prompt).tap { |asked| allow(asked).to receive(:yes?).and_raise(SignalException, "TERM") } }

    it { expect { publish }.to raise_error(Dot::Agent::Interrupted, /run `git -C #{Regexp.escape(profile)} remote add origin #{Regexp.escape(remote)}` \(skip it if origin is set\) and then `git -C /) }
  end

  describe "with a remote and the answer yes" do
    let(:remote) { File.join(root, "backup.git") }

    before do
      ProfileRepository.git(root, "init", "--quiet", "--bare", remote)
      publish
    end

    it { expect(prompt).to have_received(:yes?).with("Push the profile to #{remote}?", default: false) }
    it { expect(gh_calls).to be_empty }
  end
end
