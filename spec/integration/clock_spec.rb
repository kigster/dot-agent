# frozen_string_literal: true

require "open3"
require "rbconfig"
require_relative "../../integration/clock"

RSpec.describe Integration::Clock do
  subject(:clock) { described_class.new }

  # @return [Time] what a program started with the next environment takes for now
  def seen = Time.at(Open3.capture2(clock.tick, RbConfig.ruby, "-e", "print Time.now.to_i").first.to_i)

  it "is a minute further for each command", :aggregate_failures do
    expect(seen - Time.now).to be_within(20).of(60)
    expect(seen - Time.now).to be_within(20).of(120)
  end
end
