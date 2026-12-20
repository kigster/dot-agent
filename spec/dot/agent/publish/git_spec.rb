# frozen_string_literal: true

RSpec.describe Dot::Agent::Publish::Git do
  subject(:git) { described_class.new(command:) }

  let(:command) { instance_double(Dot::Agent::Publish::Command) }

  it "runs git with the arguments" do
    allow(command).to receive(:call).with("git", "status").and_return(:result)
    expect(git.call("status")).to eq(:result)
  end

  it "says so when git is not installed" do
    allow(command).to receive(:call).and_raise(Dot::Agent::Publish::Missing, "git")
    expect { git.call("status") }.to raise_error(Dot::Agent::ConfigError, /git is not on PATH/)
  end
end
