# frozen_string_literal: true

require "csv"
require "tmpdir"

# The profile's list of installed files, as a file: what it refuses, and that
# git merges two machines' versions of it without losing a skill. What
# installing does with it is in cli/file_manifest_spec.rb.
RSpec.describe Dot::Agent::FileManifest do
  subject(:manifest) { described_class.load(paths) }

  let(:tmp) { File.realpath(Dir.mktmpdir("file-manifest")) }
  let(:paths) { Dot::Agent::Paths.default(env: { "DOT_AGENT_ROOT" => File.join(tmp, "work") }, home: File.join(tmp, "home")) }
  let(:csv) { File.join(paths.profile, "config", "file-manifest.csv") }
  let(:content) { nil }
  let(:good) { [".agents/skills/tidy/SKILL.md", "a" * 64, "up"] }

  before do
    FileUtils.mkdir_p(File.dirname(csv))
    File.write(csv, content) if content
  end

  after { FileUtils.rm_rf(tmp) }

  # @param rows [Array<Array>]
  # @return [String]
  def table(*rows) = CSV.generate { |out| [%w[path sha256 source], *rows].each { out << it } }

  describe "when there is none" do
    it { is_expected.to be_fresh }
    its(:rows) { is_expected.to eq([]) }
  end

  describe "when it is there" do
    let(:content) { table(good) }

    it { is_expected.not_to be_fresh }
    it { expect(manifest.rows.map(&:to_h)).to eq([{ path: good[0], sha256: good[1], source: "up" }]) }
  end

  describe "when there is no profile" do
    before { FileUtils.rm_rf(paths.profile) }

    it { is_expected.to be_fresh }
  end

  # git's union merge keeps both sides' lines, so none of this is damage.
  describe "after a union merge" do
    let(:content) do
      "#{table([".agents/skills/zed/SKILL.md", "b" * 64, "up"], good)}path,sha256,source\n#{[good[0], "c" * 64, "up"].join(",")}\n#{good.join(",")}\n"
    end

    it { expect(manifest.rows.map(&:path)).to eq(%w[.agents/skills/tidy/SKILL.md .agents/skills/tidy/SKILL.md .agents/skills/zed/SKILL.md]) }
  end

  describe "a file it refuses" do
    {
      "a path that climbs" => [".agents/skills/../../.ssh/id", "a" * 64, "up"],
      "an absolute path" => ["/etc/passwd", "a" * 64, "up"],
      "a path outside ~/.agents" => [".ssh/id", "a" * 64, "up"],
      "a folder dota does not install" => [".agents/elsewhere/x", "a" * 64, "up"],
      "a folder and no file" => [".agents/skills", "a" * 64, "up"],
      "a file of git's" => [".agents/skills/tidy/.git/HEAD", "a" * 64, "up"],
      "a digest that is not one" => [".agents/skills/tidy/a", "abc", "up"],
      "no source" => [".agents/skills/tidy/a", "a" * 64, nil],
      "no path" => [nil, "a" * 64, "up"],
      "a column too many" => [".agents/skills/tidy/a", "a" * 64, "up", "x"]
    }.each do |what, row|
      describe "for #{what}" do
        let(:content) { table(row) }

        it { expect { manifest }.to raise_error(Dot::Agent::ConfigError, /file-manifest\.csv is not a file manifest dota wrote \(line 2\)/) }
      end
    end

    ["", "path\n", "path,sha256,source\n\"open", "path,sha256,source\n\xFF,x,y\n"].each do |text|
      describe "for the text #{text.inspect}" do
        let(:content) { text }

        it { expect { manifest }.to raise_error(Dot::Agent::ConfigError, /not a file manifest/) }
      end
    end

    describe "for one git left in conflict" do
      let(:content) { "path,sha256,source\n<<<<<<< HEAD\n#{good.join(",")}\n=======\n#{good.join(",")}\n>>>>>>> more\n" }

      it { expect { manifest }.to raise_error(Dot::Agent::ConfigError, /merge conflict.*delete only the lines that start with/) }

      it "reads it once those lines are gone" do
        File.write(csv, content.lines.grep_v(/^[<=>]{7}/).join)
        expect(manifest.rows.size).to eq(1)
      end
    end

    describe "for a symbolic link" do
      before { File.symlink("/etc/hosts", csv) }

      it { expect { manifest }.to raise_error(Dot::Agent::ConfigError, /symbolic link/) }
    end

    describe "for a folder" do
      before { FileUtils.mkdir_p(csv) }

      it { expect { manifest }.to raise_error(Dot::Agent::ConfigError, /not a file manifest/) }
    end
  end

  # Two machines with one profile, each of which wrote its own version of the
  # manifest and committed it: real git, a real rebase.
  describe "two machines that both changed it" do
    let(:origin) { File.join(tmp, "profile.git") }

    # @param machine [String]
    # @param skills [Hash{String => String}] name => the digit its digest is made of
    # @return [void]
    def write_on(machine, skills)
      rows = skills.map { |name, digit| described_class::Row.new(path: ".agents/skills/#{name}/SKILL.md", sha256: digit * 64, source: "up") }
      described_class::Writer.new(File.join(tmp, machine)).call(rows)
      HermeticGit.commit_all(File.join(tmp, machine), "#{machine} installed")
    end

    # @param machine [String]
    # @return [Array<Dot::Agent::FileManifest::Row>]
    def rows_on(machine) = described_class.load(paths.with(profile: File.join(tmp, machine))).rows

    # The second machine takes in what the first one committed.
    #
    # @return [Array(String, Array<String>)] what git leaves to resolve, and the skills listed after it
    def rebase_second
      HermeticGit.git(File.join(tmp, "one"), "push", "--quiet", "origin", "HEAD:main")
      HermeticGit.git(File.join(tmp, "two"), "pull", "--quiet", "--rebase", "origin", "main")
      [HermeticGit.git(File.join(tmp, "two"), "status", "--porcelain"), rows_on("two").map { it.item.delete_prefix("skills/") }.uniq]
    end

    before do
      HermeticGit.git(tmp, "init", "--quiet", "--bare", "--initial-branch", "main", origin)
      HermeticGit.git(tmp, "clone", "--quiet", origin, "one")
      FileUtils.mkdir_p(File.join(tmp, "one", "config"))
      File.write(File.join(tmp, "one", "README.md"), "a profile\n")
      HermeticGit.commit_all(File.join(tmp, "one"))
      HermeticGit.git(File.join(tmp, "one"), "push", "--quiet", "origin", "HEAD:main")
      HermeticGit.git(tmp, "clone", "--quiet", origin, "two")
    end

    it "rebases the first manifest each wrote" do
      write_on("one", "apple" => "1", "mango" => "1")
      write_on("two", "mango" => "2", "tidy" => "2")
      expect(rebase_second).to eq(["", %w[apple mango tidy]])
    end

    describe "after they had the same one" do
      before do
        write_on("one", "apple" => "1", "mango" => "1", "tidy" => "1")
        rebase_second
        write_on("one", "apple" => "3", "fig" => "3", "mango" => "3", "tidy" => "3")
        write_on("two", "apple" => "4", "mango" => "4", "tidy" => "1", "zed" => "4")
      end

      it "rebases what each made of it", :aggregate_failures do
        expect(rebase_second).to eq(["", %w[apple fig mango tidy zed]])
        expect(rows_on("two").select { it.item == "skills/apple" }.map { it.sha256[0] }).to eq(%w[3 4])
      end
    end
  end

  describe "the profile's .gitattributes" do
    subject(:attributes) { File.read(attributes_file) }

    let(:attributes_file) { File.join(paths.profile, ".gitattributes") }
    let(:rule) { "config/file-manifest.csv merge=union\n" }
    let(:write) { described_class::Writer.new(paths.profile).call([described_class::Row.new(*good)]) }

    it "gets the merge rule with the first manifest" do
      write
      expect(attributes).to eq(rule)
    end

    it "keeps what it had" do
      File.write(attributes_file, "*.md text")
      write
      expect(attributes).to eq("*.md text\n#{rule}")
    end

    it "keeps a rule somebody wrote for the manifest" do
      File.write(attributes_file, "config/file-manifest.csv -merge\n")
      write
      expect(attributes).to eq("config/file-manifest.csv -merge\n")
    end

    it("is in the template of a new profile") { expect(File.read(File.join(paths.profile_template, ".gitattributes"))).to include(rule) }

    describe "when it is a link" do
      before { File.symlink(File.join(tmp, "theirs"), attributes_file) }

      it { expect { write }.to raise_error(Dot::Agent::ConfigError, /symbolic link/) }
    end
  end
end
