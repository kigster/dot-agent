# frozen_string_literal: true

require "fileutils"
require "tmpdir"

# SafePath.tree! decides what a copy may read, and a copy follows every link,
# so the check resolves links the same way: by where they really lead.
RSpec.describe Dot::Agent::SafePath do
  let(:tmp) { File.realpath(Dir.mktmpdir("safe-path")) }
  let(:root) { File.join(tmp, "root") }

  before do
    FileUtils.mkdir_p(File.join(root, "x", "y", "z", "w"))
    FileUtils.mkdir_p(File.join(root, "t"))
    FileUtils.mkdir_p(File.join(tmp, "outside", "secret"))
    File.write(File.join(tmp, "outside", "secret", "id"), "private\n")
  end

  after { FileUtils.rm_rf(tmp) }

  # @param path [String] relative to root
  # @param target [String]
  # @return [void]
  def link(path, target) = File.symlink(target, File.join(root, path))

  # @return [Exception, nil] what tree! raised
  def check
    described_class.tree!(root)
    nil
  rescue Dot::Agent::ConfigError => e
    e
  end

  describe ".real" do
    subject { described_class.real(File.join(tmp, path)) }

    before do
      FileUtils.mkdir_p(File.join(tmp, "there"))
      File.symlink("there", File.join(tmp, "link"))
      File.symlink("loop", File.join(tmp, "loop"))
    end

    { "link" => "there", "link/not/yet" => "there/not/yet", "there/not" => "there/not", "loop/x" => "loop/x" }.each do |given, expected|
      describe given do
        let(:path) { given }

        it { is_expected.to eq(File.join(tmp, expected)) }
      end
    end

    it("ends at the root") { expect(described_class.real("/no-such-dir/x")).to eq("/no-such-dir/x") }
  end

  describe ".tree!" do
    it("accepts a tree with no links") { expect(check).to be_nil }

    describe "with a link that stays inside" do
      before { link("x/y/to-t", "../../t") }

      it { expect(check).to be_nil }
    end

    # Lexically root/x/outside/secret; through the first link, ../../outside/secret.
    describe "with a chain of links whose .. climbs from where an earlier link leads" do
      before do
        link("x/y/z/w/s", "../../../../t")
        link("x/y/z/w/L", "s/../../../../outside/secret")
      end

      it { expect(check).to be_a(Dot::Agent::ConfigError).and have_attributes(message: %r{x/y/z/w/L links to .*outside}) }
    end

    describe "with a link to a sibling whose name starts with the root's" do
      before do
        FileUtils.mkdir_p("#{root}-evil")
        link("x/sibling", "../../root-evil")
      end

      it { expect(check).to be_a(Dot::Agent::ConfigError).and have_attributes(message: /outside/) }
    end

    describe "with a link that leads nowhere" do
      before { link("x/gone", "missing") }

      it { expect(check).to be_a(Dot::Agent::ConfigError).and have_attributes(message: %r{x/gone .*leads nowhere}) }
    end

    describe "with two folders that link to each other" do
      before do
        FileUtils.mkdir_p(File.join(root, "a"))
        FileUtils.mkdir_p(File.join(root, "b"))
        link("a/to-b", "../b")
        link("b/to-a", "../a")
      end

      it { expect(check).to be_a(Dot::Agent::ConfigError).and have_attributes(message: /a folder that holds it/) }
    end

    describe "with a link to itself" do
      before { link("x/self", "self") }

      it { expect(check).to be_a(Dot::Agent::ConfigError).and have_attributes(message: /loops/) }
    end
  end

  describe ".relative!" do
    it { expect(described_class.relative!("skills/tidy")).to eq("skills/tidy") }

    ["", "/abs", "../up", "a/../b", "a//b", "./a", "a/.", "a\\b", "a\0b", "a\nb", nil, 3].each do |value|
      it("refuses #{value.inspect}") do
        expect { described_class.relative!(value) }.to raise_error(Dot::Agent::ConfigError, /is not a relative path/)
      end
    end
  end

  describe ".relative?" do
    it { expect(described_class).to be_relative("a/b") }
    it { expect(described_class).not_to be_relative("../b") }
  end

  describe ".name?" do
    it { expect(described_class).to be_name("tidy") }
    it { expect(described_class).not_to be_name("a/b") }
    it { expect(described_class).not_to be_name("..") }
  end

  describe ".child!" do
    subject(:child) { described_class.child!(root, relative) }

    let(:relative) { "x/y" }

    it { is_expected.to eq(File.join(root, "x", "y")) }

    describe "with a symlink at the root" do
      let(:alias_root) { File.join(tmp, "alias") }

      before { File.symlink(root, alias_root) }

      it { expect { described_class.child!(alias_root, "x") }.to raise_error(Dot::Agent::ConfigError, /symbolic link/) }
    end

    describe "with a symlink on the way" do
      let(:relative) { "t/hop" }

      before { link("t/hop", "../x") }

      it { expect { child }.to raise_error(Dot::Agent::ConfigError, /#{Regexp.escape(File.join(root, "t", "hop"))} is a symbolic link/) }
    end

    describe "with an unsafe relative path" do
      let(:relative) { "../outside" }

      it { expect { child }.to raise_error(Dot::Agent::ConfigError, /not a relative path/) }
    end
  end

  describe ".plain_tree?" do
    it { expect(described_class.plain_tree?(File.join(root, "x"))).to be(true) }

    describe "with a file" do
      before { File.write(File.join(root, "f"), "text") }

      it { expect(described_class.plain_tree?(File.join(root, "f"))).to be(true) }
    end

    describe "with a link" do
      before { link("l", "t") }

      it { expect(described_class.plain_tree?(File.join(root, "l"))).to be(false) }
    end

    describe "with a missing path" do
      it { expect(described_class.plain_tree?(File.join(root, "nothing"))).to be(false) }
    end

    describe "with a .git folder inside" do
      before { FileUtils.mkdir_p(File.join(root, "x", ".git")) }

      it { expect(described_class.plain_tree?(File.join(root, "x"))).to be(false) }
    end

    describe "with a link below" do
      before { link("x/l", "t") }

      it { expect(described_class.plain_tree?(File.join(root, "x"))).to be(false) }
    end
  end

  describe ".write_atomically" do
    let(:target) { File.join(root, "t", "out.txt") }

    before { described_class.write_atomically(target, "hello\n") }

    it { expect(File.read(target)).to eq("hello\n") }
    it { expect(Dir.children(File.join(root, "t"))).to eq(["out.txt"]) }

    describe "with a mode" do
      before { described_class.write_atomically(target, "secret\n", mode: 0o600) }

      it { expect(File.stat(target).mode & 0o777).to eq(0o600) }
    end

    describe "with scratch left by an earlier, killed run" do
      before do
        File.write(File.join(root, "t", ".out.txt.dot-agent-999999999"), "partial")
        described_class.write_atomically(target, "again\n")
      end

      it { expect(File.read(target)).to eq("again\n") }
      it { expect(Dir.children(File.join(root, "t"))).to eq(["out.txt"]) }
    end

    describe "when the rename fails" do
      subject(:write) { described_class.write_atomically(File.join(root, "t"), "text") }

      it { expect { write }.to raise_error(SystemCallError) }
    end
  end

  describe ".scratch_beside" do
    subject(:scratch) { described_class.scratch_beside(File.join(tmp, "no-such-dir", "out.txt")) }

    it { is_expected.to eq(File.join(tmp, "no-such-dir", ".out.txt.dot-agent-#{Process.pid}")) }
  end

  describe ".fingerprint" do
    let(:file) { File.join(root, "f") }

    before { File.write(file, "one") }

    it { expect(described_class.fingerprint(file)).to match(/\Afile:\h{64}\z/) }
    it { expect(described_class.fingerprint(File.join(root, "nothing"))).to be_nil }

    describe "with a link" do
      before { link("l", "f") }

      it { expect(described_class.fingerprint(File.join(root, "l"))).to eq("link:f") }
    end

    describe "with a folder" do
      let(:folder) { File.join(root, "x") }

      it { expect(described_class.fingerprint(folder)).to match(/\Adir:\h{64}\z/) }

      it "changes when a file's bytes change" do
        File.write(File.join(folder, "a"), "1")
        before_edit = described_class.fingerprint(folder)
        File.write(File.join(folder, "a"), "2")
        expect(described_class.fingerprint(folder)).not_to eq(before_edit)
      end
    end
  end

  describe ".content_fingerprint" do
    let(:folder) { File.join(root, "x") }

    it { expect(described_class.content_fingerprint(File.join(root, "nothing"))).to be_nil }

    describe "with a file" do
      before { File.write(File.join(root, "f"), "one") }

      it { expect(described_class.content_fingerprint(File.join(root, "f"))).to match(/\Afile:\h{64}\z/) }
    end

    describe "with a link to a file" do
      before do
        File.write(File.join(root, "t", "f"), "same")
        link("x/f", "../t/f")
        File.write(File.join(tmp, "plain"), "same")
      end

      it "equals a plain copy, which is how a source and its copy compare equal" do
        expect(described_class.content_fingerprint(File.join(root, "x", "f")))
          .to eq(described_class.content_fingerprint(File.join(tmp, "plain")))
      end
    end

    describe "with a .git folder inside" do
      it "leaves it out of the comparison" do
        bare = described_class.content_fingerprint(folder)
        FileUtils.mkdir_p(File.join(folder, ".git"))
        expect(described_class.content_fingerprint(folder)).to eq(bare)
      end
    end
  end
end
