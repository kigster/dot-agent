# frozen_string_literal: true

require "tmpdir"

# What a new clone would not give back, against a real repository.
RSpec.describe Dot::Agent::Removal::Strays do
  subject(:strays) do
    Dot::Agent::Removal::FreshClone.open(directory:, commit: "HEAD", scratch:, runner: Dot::Agent::Sources::Runner.new) do |clone|
      described_class.new(directory:, clone:).call
    end
  end

  let(:root) { File.realpath(Dir.mktmpdir("strays")) }
  let(:directory) { File.join(root, "profile") }
  let(:scratch) { File.join(root, "scratch") }

  before do
    FileUtils.mkdir_p(directory)
    HermeticGit.git(directory, "init", "--quiet", "--initial-branch", "main")
    write("about.md", "about\n")
    HermeticGit.commit_all(directory)
  end

  after { FileUtils.rm_rf(root) }

  # @param relative [String]
  # @param body [String]
  # @return [String] its path
  def write(relative, body)
    path = File.join(directory, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.binwrite(path, body)
    path
  end

  # Commits a file the disk need not have, so names that differ only in case can both be there.
  #
  # @param relative [String]
  # @param body [String]
  # @return [void]
  def commit_only(relative, body)
    sha = HermeticGit.git(directory, "hash-object", "-w", write(".git/body", body)).strip
    HermeticGit.git(directory, "update-index", "--add", "--cacheinfo", "100644,#{sha},#{relative}")
    HermeticGit.git(directory, "commit", "--quiet", "-m", "Add #{relative}")
  end

  it { is_expected.to eq([]) }

  it "leaves no scratch repository" do
    strays
    expect(File).not_to exist(scratch)
  end

  describe "file modes" do
    before { File.chmod(0o755, File.join(directory, "about.md")) }

    it("hold no text") { is_expected.to eq([]) }
  end

  describe "empty folders" do
    before { FileUtils.mkdir_p(File.join(directory, "drafts/old")) }

    it("hold no text") { is_expected.to eq([]) }
  end

  describe "a file of many megabytes" do
    let(:body) { "0123456789abcdef" * (1 << 20) }

    before do
      write("big.bin", body)
      HermeticGit.commit_all(directory)
    end

    it { is_expected.to eq([]) }

    it "is one when its last byte differs" do
      write("big.bin", "#{body[..-2]}!")
      expect(strays).to eq(%w[big.bin])
    end
  end

  # Sparse, so it takes no space; reading it would take minutes.
  describe "a file of a hundred gigabytes that is not committed" do
    before { File.open(File.join(directory, "huge.img"), "wb") { it.truncate(100 * (1 << 30)) } }

    it("is named without being read") { is_expected.to eq(%w[huge.img]) }
  end

  describe "a name that differs only in case" do
    before { File.rename(File.join(directory, "about.md"), File.join(directory, "About.md")) }

    it("is no loss when the text is there") { is_expected.to eq([]) }

    it "is one when the text is not" do
      write("About.md", "other\n")
      expect(strays).to eq(%w[About.md])
    end

    it "is no loss when either of two such files has the text" do
      commit_only("ABOUT.md", "other\n")
      write("About.md", "other\n")
      expect(strays).to eq([])
    end
  end

  describe "a name whose accents are spelled another way" do
    before do
      commit_only("caf\u00e9.md", "coffee\n")
      write("cafe\u0301.md", "coffee\n")
    end

    it { is_expected.to eq([]) }
  end

  describe "a link" do
    before do
      File.symlink("about.md", File.join(directory, "me.md"))
      HermeticGit.commit_all(directory)
    end

    it { is_expected.to eq([]) }

    it "is one when it leads elsewhere" do
      File.delete(File.join(directory, "me.md"))
      File.symlink("elsewhere.md", File.join(directory, "me.md"))
      expect(strays).to eq(%w[me.md])
    end

    it "is one in place of a file with the text of its target" do
      File.delete(File.join(directory, "about.md"))
      File.symlink("about\n", File.join(directory, "about.md"))
      expect(strays).to eq(%w[about.md])
    end
  end

  describe "a pipe" do
    before { File.mkfifo(File.join(directory, "about.pipe")) }

    it("is named, and not waited for") { is_expected.to eq(%w[about.pipe]) }
  end
end
