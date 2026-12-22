# frozen_string_literal: true

require "csv"
require "digest"
require "tmpdir"

# The record of what dota installed on this machine. It decides what may be
# deleted, so most of this is about what it refuses to believe.
RSpec.describe Dot::Agent::InstallRecord do
  subject(:record) { described_class.load(paths) }

  let(:tmp) { File.realpath(Dir.mktmpdir("install-record")) }
  let(:home) { File.join(tmp, "home") }
  let(:codex) { File.join(home, ".codex") }
  let(:paths) do
    Dot::Agent::Paths.new(resources: File.join(tmp, "resources"), work: File.join(tmp, "work"),
                          agents: at(".agents"), claude: at(".claude"), home:, codex:)
  end
  let(:csv) { at(".agents/.dot-agent-installed.csv") }
  let(:skill) { at(".agents/skills/tidy") }
  # The rows an earlier run recorded.
  let(:content) { nil }

  before do
    write(csv, content) if content
    write(at(".agents/skills/tidy/SKILL.md"), "tidy\n")
    write(at(".agents/skills/tidy/scripts/run.sh"), "run\n")
    write(at(".agents/AGENTS.md"), "# rules\n")
  end

  after { FileUtils.rm_rf(tmp) }

  # @param relative [String]
  # @return [String] the path below the scratch home
  def at(relative) = File.join(home, relative)

  # @param path [String]
  # @param body [String]
  # @return [void]
  def write(path, body)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end

  # @param target [String]
  # @param path [String]
  # @return [void]
  def link(target, path)
    FileUtils.mkdir_p(File.dirname(path))
    File.symlink(target, path)
  end

  # @param rows [Array<Array>] path, kind, sha256, target
  # @return [String] a record holding them, each file written by dota
  def table(*rows)
    marked = rows.map { it[1] == "file" && it.size == 4 ? [*it, "dota"] : [*it, nil] }
    CSV.generate { |out| [%w[path kind sha256 target written_by], *marked].each { out << it } }
  end

  # @param text [String]
  # @return [String]
  def sha(text) = Digest::SHA256.hexdigest(text)

  describe "what it writes" do
    subject(:written) { File.read(csv) }

    let(:expected) do
      <<~CSV
        path,kind,sha256,target,written_by
        .agents/AGENTS.md,file,#{sha("# rules\n")},,dota
        .agents/skills/tidy/SKILL.md,file,#{sha("tidy\n")},,dota
        .agents/skills/tidy/scripts/run.sh,file,#{sha("run\n")},,dota
        .claude/skills/tidy,link,,../../.agents/skills/tidy,
      CSV
    end

    before do
      link("../../.agents/skills/tidy", at(".claude/skills/tidy"))
      [at(".claude/skills/tidy"), skill, at(".agents/AGENTS.md")].each { record.add(it) }
      record.save
    end

    it("has one row per file and link, sorted by path, relative to the home") { expect(written).to eq(expected) }
    it("leaves no scratch file") { expect(Dir.children(paths.agents).sort).to eq(%w[.dot-agent-installed.csv AGENTS.md skills]) }
    it("reads back as it was") { expect(described_class.load(paths).rows).to eq(record.rows) }
  end

  describe "a record with nothing in it" do
    before { record.save }

    it("creates no file") { expect(File).not_to exist(csv) }
  end

  describe "a folder outside the home directory" do
    let(:codex) { File.join(tmp, "opt", "codex") }
    let(:instructions) { File.join(codex, "AGENTS.md") }

    before do
      link(at(".agents/AGENTS.md"), instructions)
      record.add(instructions)
      record.save
    end

    it("is recorded by its absolute path") { expect(File.read(csv)).to include("#{instructions},link,,#{at(".agents/AGENTS.md")},\n") }
    it { expect(described_class.load(paths)).to be_installed(instructions) }
  end

  describe "#add" do
    it { expect(record.add(skill).size).to eq(2) }

    it "drops the rows of files the item no longer has" do
      record.add(skill)
      File.delete(File.join(skill, "scripts/run.sh"))
      record.add(skill)
      expect(record.rows.map(&:path)).to eq(%w[.agents/skills/tidy/SKILL.md])
    end

    # The copy never writes any of these, so a folder holding one is not dota's.
    describe "when the folder holds a link" do
      before { link("/etc/hosts", File.join(skill, "hosts")) }

      it { expect(record.add(skill)).to be_nil }
      it { expect(record.tap { it.add(skill) }.rows).to be_empty }
    end

    describe "when a file name cannot be written to the record" do
      before { write(File.join(skill, "two\nlines"), "x") }

      it { expect(record.add(skill)).to be_nil }
    end

    describe "when the path is not a place dota installs into" do
      before { write(at("notes/a.md"), "mine\n") }

      it { expect(record.add(at("notes/a.md"))).to be_nil }
    end

    describe "when nothing is there" do
      it { expect(record.add(at(".agents/skills/none"))).to be_nil }
    end
  end

  # The question other commands ask before they touch a skill or a plugin.
  describe "#installed?" do
    before do
      link("../.agents/skills", at(".claude/skills"))
      record.add(skill)
      record.add(at(".claude/skills"))
    end

    it("for a folder dota copied") { expect(record).to be_installed(skill) }
    it("for a file in it") { expect(record).to be_installed(File.join(skill, "SKILL.md")) }
    it("for a link dota made") { expect(record).to be_installed(at(".claude/skills")) }
    it("for the copy, reached through that link") { expect(record).to be_installed(at(".claude/skills/tidy")) }
    it("for a path that is not there") { expect(record).not_to be_installed(at(".agents/skills/none")) }

    it "for a copy edited since, which is still not the user's own" do
      File.write(File.join(skill, "SKILL.md"), "edited\n")
      expect(record).to be_installed(skill)
    end

    it "for a folder somebody made" do
      write(at(".agents/skills/mine/SKILL.md"), "mine\n")
      expect(record).not_to be_installed(at(".agents/skills/mine"))
    end

    it "for a folder whose name starts like an installed one" do
      write(at(".agents/skills/tidy-too/SKILL.md"), "mine\n")
      expect(record).not_to be_installed(at(".agents/skills/tidy-too"))
    end

    it "for a link somebody repointed" do
      File.delete(at(".claude/skills"))
      link("../elsewhere", at(".claude/skills"))
      expect(record).not_to be_installed(at(".claude/skills"))
    end

    it "for a link somebody made to an installed skill" do
      link(skill, at(".codex/skills/tidy"))
      expect(record).not_to be_installed(at(".codex/skills/tidy"))
    end
  end

  describe "#own_link?" do
    before do
      link("../../.agents/skills/tidy", at(".claude/skills/tidy"))
      record.add(at(".claude/skills/tidy"))
      record.add(skill)
    end

    it("is true for a link dota made") { expect(record.own_link?(at(".claude/skills/tidy"))).to be(true) }
    it("is false for a folder that holds one") { expect(record.own_link?(at(".claude/skills"))).to be(false) }
    it("is false for a file dota wrote") { expect(record.own_link?(File.join(skill, "SKILL.md"))).to be(false) }

    it "is false for somebody's link to a folder that holds one" do
      File.rename(at(".claude"), at("dotfiles"))
      link("dotfiles", at(".claude"))
      expect([record.installed?(at(".claude")), record.own_link?(at(".claude"))]).to eq([true, false])
    end

    it "is false once it leads somewhere else" do
      File.delete(at(".claude/skills/tidy"))
      link("../../elsewhere", at(".claude/skills/tidy"))
      expect(record.own_link?(at(".claude/skills/tidy"))).to be(false)
    end
  end

  describe "#unchanged?" do
    before { record.add(skill) }

    it { expect(record).to be_unchanged(skill) }
    it("not for something it has no row for") { expect(record).not_to be_unchanged(at(".agents/AGENTS.md")) }

    { "an edited file" => ->(dir) { File.write(File.join(dir, "SKILL.md"), "edited\n") },
      "an added file" => ->(dir) { File.write(File.join(dir, "NOTES.md"), "mine\n") },
      "a missing file" => ->(dir) { File.delete(File.join(dir, "SKILL.md")) },
      "a .git folder" => ->(dir) { FileUtils.mkdir_p(File.join(dir, ".git")) },
      "an added link" => ->(dir) { File.symlink("SKILL.md", File.join(dir, "alias.md")) } }.each do |what, change|
      it "not with #{what}" do
        change.call(skill)
        expect(record).not_to be_unchanged(skill)
      end
    end
  end

  describe "#names_under" do
    before { [skill, at(".agents/AGENTS.md")].each { record.add(it) } }

    it { expect(record.names_under(at(".agents/skills"))).to eq(%w[tidy]) }
    it { expect(record.names_under(at(".agents/plugins"))).to eq([]) }
  end

  describe "#forget" do
    before do
      [skill, at(".agents/AGENTS.md")].each { record.add(it) }
      record.forget(skill)
    end

    it { expect(record.rows.map(&:path)).to eq(%w[.agents/AGENTS.md]) }
  end

  describe "#status" do
    subject(:status) { record.status(record.rows.first) }

    let(:path) { ".agents/skills/tidy/SKILL.md" }
    let(:content) { table([path, "file", sha("tidy\n"), nil]) }

    it { is_expected.to eq(:unchanged) }

    describe "when the file was edited" do
      before { File.write(at(path), "edited\n") }

      it { is_expected.to eq(:changed) }
    end

    describe "when a link with the same content took its place" do
      before do
        FileUtils.mv(at(path), at("moved.md"))
        link(at("moved.md"), at(path))
      end

      it { is_expected.to eq(:changed) }
    end

    describe "when it is gone" do
      before { File.delete(at(path)) }

      it { is_expected.to eq(:gone) }
    end

    describe "when a folder on the way is a link" do
      before do
        FileUtils.mv(at(".agents/skills"), at("my-skills"))
        link(at("my-skills"), at(".agents/skills"))
      end

      it { is_expected.to eq(:through_link) }
    end

    # Well-formed links in places dota makes none: another CODEX_HOME's, or
    # an attempt to have a link of the user's deleted.
    { ".claude/skills/mine" => "/home/alan/work/mine", ".claude/projects/x" => "../../.agents/x", "/opt/codex/AGENTS.md" => "/x",
      ".claude/CLAUDE.md" => "../.agents-too/AGENTS.md", ".agents/skills/tidy" => "../../.agents/x" }.each do |place, target|
      describe "for the link #{place} -> #{target}" do
        let(:content) { table([place, "link", nil, target]) }

        it { is_expected.to eq(:elsewhere) }
        it { expect(record).not_to be_unchanged(File.expand_path(place, home)) }

        it "keeps the row, for the environment it belongs to" do
          record.add(at(".agents/AGENTS.md"))
          record.save
          expect(File.read(csv)).to include("#{place},link,,#{target},\n")
        end
      end
    end
  end

  # AGENTS_DIR, CODEX_HOME and the like can point outside the home directory.
  describe "an ~/.agents outside the home directory" do
    let(:paths) { super().with(agents: File.join(tmp, "opt", "agents")) }
    let(:csv) { File.join(paths.agents, ".dot-agent-installed.csv") }
    let(:copy) { File.join(paths.agents, "skills", "tidy", "SKILL.md") }

    before do
      write(copy, "tidy\n")
      record.add(File.dirname(copy))
      record.save
    end

    it("records absolute paths") { expect(File.read(csv)).to include("#{copy},file,#{sha("tidy\n")},,dota\n") }
    it { expect(described_class.load(paths).status(record.rows.first)).to eq(:unchanged) }
    it { expect(described_class.load(paths)).to be_installed(File.dirname(copy)) }

    it "refuses a file outside both" do
      File.write(csv, "/etc/passwd,file,#{sha("x")},,dota\n", mode: "a")
      expect { described_class.load(paths) }.to raise_error(Dot::Agent::ConfigError, /line 3/)
    end
  end

  describe "#delete" do
    let(:content) { table }

    it { expect { record.delete }.to change { File.exist?(csv) }.to(false) }
    it("twice") { expect { 2.times { record.delete } }.not_to raise_error }
  end

  describe "#status outside the home directory" do
    subject(:status) { record.status(record.rows.first) }

    let(:codex) { File.join(tmp, "opt", "codex") }
    let(:instructions) { File.join(codex, "AGENTS.md") }
    let(:content) { table([instructions, "link", nil, at(".agents/AGENTS.md")]) }

    before { link(at(".agents/AGENTS.md"), instructions) }

    it { is_expected.to eq(:unchanged) }

    describe "when the folder there is a link" do
      before do
        FileUtils.mv(codex, File.join(tmp, "real-codex"))
        link(File.join(tmp, "real-codex"), codex)
      end

      it { is_expected.to eq(:through_link) }
    end
  end

  describe "a record it refuses" do
    let(:good) { "a" * 64 }

    {
      "a path that climbs out" => ["../x", "file", "a" * 64, nil],
      "a path that climbs out of an allowed folder" => [".agents/skills/../../.ssh/id", "file", "a" * 64, nil],
      "an empty path" => ["", "file", "a" * 64, nil],
      "no path" => [nil, "file", "a" * 64, nil],
      "a control character in a path" => ["a\nb", "file", "a" * 64, nil],
      "an unknown kind" => [".agents/skills/x/a", "dir", "a" * 64, nil],
      "a digest that is not one" => [".agents/skills/x/a", "file", "abc", nil],
      "no digest" => [".agents/skills/x/a", "file", nil, nil],
      "a file with a target" => [".agents/skills/x/a", "file", "a" * 64, "y"],
      "a link with no target" => [".agents/skills/x/a", "link", nil, nil],
      "a link with a digest" => [".agents/skills/x/a", "link", "a" * 64, "y"],
      "a column too many" => [".agents/skills/x/a", "file", "a" * 64, nil, "more"],
      "an absolute climb" => ["/etc/../x", "file", "a" * 64, nil]
    }.each do |what, row|
      describe "for #{what}" do
        let(:content) { table(row) }

        it { expect { record }.to raise_error(Dot::Agent::ConfigError, /dot-agent-installed\.csv is not an install record/) }
      end
    end

    # Files are only ever copied into ~/.agents, so these are nobody's mistake.
    [".ssh/id_ed25519", "/etc/passwd", ".claude/settings.json", ".agents/elsewhere/x", ".agents/skills", ".agents/.backups/skills/x",
     ".agents/skills/tidy/.git/HEAD", ".agents/skills/tidy/.GIT/HEAD", ".agents-too/skills/x"].each do |place|
      describe "for the file #{place}" do
        let(:content) { table([place, "file", good, nil]) }

        it { expect { record }.to raise_error(Dot::Agent::ConfigError, /line 2/) }
      end
    end

    describe "for an absolute path inside the home directory" do
      let(:content) { table([File.join(skill, "SKILL.md"), "file", good, nil]) }

      it { expect { record }.to raise_error(Dot::Agent::ConfigError, /line 2/) }
    end

    describe "for one path twice" do
      let(:content) { table([".agents/skills/x/a", "file", good, nil], [".agents/skills/x/a", "link", nil, "y"]) }

      it { expect { record }.to raise_error(Dot::Agent::ConfigError, /line 3/) }
    end

    ["", "path,kind\n", "{}\n", "path,kind,sha256,target\n\"open", "path,kind,sha256,target\n\n",
     "<<<<<<< HEAD\npath,kind,sha256,target\n", "path,kind,sha256,target\n\xFF,file,#{"a" * 64},\n",
     "path,kind,sha256,target\n.agents/skills/x/a,file,#{"a" * 64},,dota\n",
     "path,kind,sha256,target,written_by\n.agents/skills/x/a,file,#{"a" * 64},\n",
     "path,kind,sha256,target,written_by\n.agents/skills/x/a,file,#{"a" * 64},,\n",
     "path,kind,sha256,target,written_by\n.agents/skills/x/a,file,#{"a" * 64},,me\n",
     "path,kind,sha256,target,written_by\n.claude/skills/x,link,,../../.agents/skills/x,dota\n"].each do |text|
      describe "for the text #{text.inspect}" do
        let(:content) { text }

        it { expect { record }.to raise_error(Dot::Agent::ConfigError, /not an install record/) }
      end
    end

    describe "for a record that is a link" do
      before { link("/etc/hosts", csv) }

      it { expect { record }.to raise_error(Dot::Agent::ConfigError, /symbolic link/) }
    end

    describe "for a record that is a folder" do
      before { FileUtils.mkdir_p(csv) }

      it { expect { record }.to raise_error(Dot::Agent::ConfigError, /not an install record/) }
    end
  end

  describe "a copy that was there before" do
    before do
      record.add(skill, adopted: true)
      record.add(at(".agents/AGENTS.md"))
      record.save
    end

    let(:again) { described_class.load(paths) }

    it("is marked, on disk too") { expect(again).to be_adopted(skill) }
    it("is installed and unchanged like any other") { expect(again).to be_installed(skill).and(be_unchanged(skill)) }
    it("has the status of any other") { expect(again.rows.map { again.status(it) }).to all(eq(:unchanged)) }
    it("does not mark what dota wrote") { expect(again).not_to be_adopted(at(".agents/AGENTS.md")) }
    it("loses the mark when dota writes it") { expect { again.add(skill) }.to change { again.adopted?(skill) }.to(false) }
  end

  describe "a record from before copies were marked" do
    let(:content) do
      "path,kind,sha256,target\n.agents/AGENTS.md,file,#{sha("# rules\n")},\n.agents/skills/tidy/SKILL.md,file,#{sha("tidy\n")},\n" \
        ".agents/skills/tidy/scripts/run.sh,file,#{sha("run\n")},\n.claude/skills/tidy,link,,../../.agents/skills/tidy\n"
    end

    it("takes each copy for one that was there, since it cannot tell") { expect(record).to be_adopted(skill) }
    it("knows that dota wrote AGENTS.md") { expect(record).not_to be_adopted(at(".agents/AGENTS.md")) }
    it("keeps the links") { expect(record.rows.last).to have_attributes(kind: "link", written_by: nil) }

    it "is saved with the mark" do
      record.save
      expect(File.read(csv)).to include("path,kind,sha256,target,written_by\n", "SKILL.md,file,#{sha("tidy\n")},,unknown\n")
    end
  end

  describe "a record saved with Windows line ends" do
    let(:content) { table([".agents/skills/x/a", "file", "a" * 64, nil]).gsub("\n", "\r\n") }

    it { expect(record.rows.map(&:path)).to eq(%w[.agents/skills/x/a]) }
  end
end
