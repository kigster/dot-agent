# frozen_string_literal: true

RSpec.describe Dot::Agent::Concept::Library do
  it { expect { described_class.load("json") }.not_to raise_error }

  it "turns a missing library into an error the Launcher prints" do
    expect { described_class.load("no/such/library") }
      .to raise_error(Dot::Agent::Error, %r{cannot load no/such/library \(.+\); reinstall dot-agent})
  end
end
