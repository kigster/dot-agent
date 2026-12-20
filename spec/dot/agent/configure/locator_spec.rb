# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::Configure::Locator do
  subject(:locator) { described_class.new(path) }

  let(:root) { File.realpath(Dir.mktmpdir("locator-")) }
  let(:first) { File.join(root, "first") }
  let(:second) { File.join(root, "second") }
  let(:path) { [first, second].join(File::PATH_SEPARATOR) }

  before do
    FileUtils.mkdir_p([first, second, File.join(first, "folder")])
    File.write(File.join(first, "plain"), "")
    File.write(File.join(second, "plain"), "")
    File.write(File.join(second, "tool"), "")
    FileUtils.chmod(0o755, [File.join(second, "plain"), File.join(second, "tool")])
  end

  after { FileUtils.remove_entry(root) }

  it { expect(locator.find("tool")).to eq(File.join(second, "tool")) }
  it { expect(locator.find("plain")).to eq(File.join(second, "plain")) }
  it { expect(locator.find("folder")).to be_nil }
  it { expect(locator.find("absent")).to be_nil }
  it { expect(described_class.new(nil).find("tool")).to be_nil }
  it { expect(described_class.new("").find("tool")).to be_nil }
  it { expect { locator.find("to\0ol") }.to raise_error(ArgumentError, /null byte/) }

  describe "a path with a slash" do
    it { expect(locator.find(File.join(second, "tool"))).to eq(File.join(second, "tool")) }
    it { expect(locator.find(File.join(first, "plain"))).to be_nil }
    it { expect(locator.find(File.join(second, "..", "second", "tool"))).to eq(File.join(second, "tool")) }
  end

  describe "an empty PATH entry" do
    let(:path) { ["", second].join(File::PATH_SEPARATOR) }

    # A bare name handed to the operating system would treat the empty entry
    # as the current directory; the lookup must not.
    it "does not find a program in the current directory" do
      File.write(File.join(root, "here"), "")
      FileUtils.chmod(0o755, File.join(root, "here"))
      Dir.chdir(root) { expect(locator.find("here")).to be_nil }
    end
  end

  describe "a relative PATH entry" do
    let(:path) { "second" }

    it { Dir.chdir(root) { expect(locator.find("tool")).to eq(File.join(second, "tool")) } }
  end
end
