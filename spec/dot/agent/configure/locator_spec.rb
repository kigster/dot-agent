# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::Configure::Locator do
  subject(:locator) { described_class.new([first, second].join(File::PATH_SEPARATOR)) }

  let(:root) { Dir.mktmpdir("locator-") }
  let(:first) { File.join(root, "first") }
  let(:second) { File.join(root, "second") }

  before do
    FileUtils.mkdir_p([first, second])
    File.write(File.join(first, "plain"), "")
    File.write(File.join(second, "plain"), "")
    File.write(File.join(second, "tool"), "")
    FileUtils.chmod(0o755, [File.join(second, "plain"), File.join(second, "tool")])
    FileUtils.mkdir_p(File.join(first, "folder"))
  end

  after { FileUtils.remove_entry(root) }

  it { expect(locator.find("tool")).to eq(File.join(second, "tool")) }
  it { expect(locator.find("plain")).to eq(File.join(second, "plain")) }
  it { expect(locator.find("folder")).to be_nil }
  it { expect(locator.find("absent")).to be_nil }
  it { expect(described_class.new(nil).find("tool")).to be_nil }
  it { expect(described_class.new("").find("tool")).to be_nil }
end
