# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::Copier::Pending do
  subject(:items) { described_class.new(file).items }

  let(:dir) { Dir.mktmpdir("pending") }
  let(:file) { File.join(dir, "copying.json") }

  after { FileUtils.rm_rf(dir) }

  it("is empty without a file") { is_expected.to eq({}) }

  it "reads back what an earlier run noted" do
    described_class.new(file).add("skills/tidy", "dir:1")
    expect(items).to eq("skills/tidy" => "dir:1")
  end

  it "leaves no file once cleared" do
    described_class.new(file).tap { it.add("skills/tidy", "dir:1") }.clear
    expect(File).not_to exist(file)
  end

  ["{", "[]", '{"../x": "dir:1"}', '{"/etc/x": "dir:1"}', '{"skills/x": 1}'].each do |text|
    it "takes nothing from #{text}" do
      File.write(file, text)
      expect(items).to eq({})
    end
  end
end
