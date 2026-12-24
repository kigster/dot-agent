# frozen_string_literal: true

require "tmpdir"

# A repository that was copied is the one git would have made.
RSpec.describe GitCache do
  let(:root) { Dir.mktmpdir("git-cache-spec") }
  let(:seed) { File.join(root, "seed") }

  before do
    FileUtils.mkdir_p(seed)
    File.write(File.join(seed, "a.md"), "a\n")
    HermeticGit.git(seed, "init", "--quiet", "--initial-branch=main")
    HermeticGit.commit_all(seed, "Start")
  end

  after do
    described_class.enable!
    FileUtils.rm_rf(root)
  end

  # @param name [String]
  # @return [Array] what git says of a new clone of the seed, and its configuration, with its own path left out
  def clone(name)
    path = File.join(root, name)
    HermeticGit.git(root, "clone", "--quiet", seed, path)
    [HermeticGit.git(path, "status", "--branch", "--porcelain"), HermeticGit.git(path, "log", "--all", "--format=%H %D"),
     HermeticGit.git(path, "fsck", "--strict"), File.read(File.join(path, ".git/config")), Dir.children(path).sort]
  end

  it "copies what git would make", :aggregate_failures do
    first, copied = [clone("one"), clone("two")]
    described_class.disable!
    expect(described_class).not_to be_enabled
    expect([first, copied]).to all(eq(clone("three")))
  end

  it "makes a new clone once the source has changed" do
    clone("one")
    File.write(File.join(seed, "b.md"), "b\n")
    HermeticGit.commit_all(seed, "More")
    expect(clone("two").last).to eq(%w[.git a.md b.md])
  end

  it "keeps copies apart" do
    clone("one")
    HermeticGit.git(File.join(root, "one"), "config", "user.name", "Somebody")
    clone("two")
    expect(File.read(File.join(root, "two/.git/config"))).not_to include("Somebody")
  end
end
