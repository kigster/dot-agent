# frozen_string_literal: true

require "open3"
require "timeout"

RSpec.describe "resources/bin/create-branch-name" do
  subject(:result) { Timeout.timeout(10) { Open3.capture3({ "USER" => "alan" }, script, *words) } }

  let(:script) { File.expand_path("../resources/bin/create-branch-name", __dir__) }
  let(:words) { %w[fix login bug] }

  it "makes a name of the words", :aggregate_failures do
    expect(result.last.exitstatus).to eq(0)
    expect(result.first).to eq("alan/fix-login-bug\n")
  end

  describe "with words that make a name over 50 characters" do
    let(:words) { %w[a very long description of the work that goes well past the limit] }

    it "says so once and fails", :aggregate_failures do
      expect(result.last.exitstatus).to eq(1)
      expect(result.first).to eq("")
      expect(result[1].scan("Branch name is too long").size).to eq(1)
    end
  end
end
