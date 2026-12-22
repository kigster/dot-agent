# frozen_string_literal: true

require "stringio"
require "tmpdir"

# A skill somebody wrote in ~/.agents, identical to what the profile installs:
# dota records it, but never wrote it, so it may be the only copy there is.
RSpec.describe "a copy dota found and did not write" do # rubocop:disable RSpec/DescribeClass
  let(:home) { File.realpath(Dir.mktmpdir("adopted")) }
  let(:paths) do
    Dot::Agent::Paths.new(resources: at("gem"), work: at("work"), agents: at(".agents"), claude: at(".claude"), home:)
  end
  let(:err) { StringIO.new }
  let(:output) { err.string }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:mine) { at(".agents/skills/mine") }
  let(:body) { { "SKILL.md" => "mine\n", "notes/a.md" => "a\n" } }
  let(:backups) { Dir.glob(at(".agents/.backups/skills/*")) }

  before do
    write("gem/config/AGENTS.md", "# rules\n")
    write("work/skills/other/SKILL.md", "other\n")
    body.each { |file, text| [".agents", "work"].each { write("#{it}/skills/mine/#{file}", text) } }
    copy
  end

  after { FileUtils.rm_rf(home) }

  # @param relative [String]
  # @return [String]
  def at(relative) = File.join(home, relative)

  # @param relative [String]
  # @param text [String]
  # @return [void]
  def write(relative, text)
    FileUtils.mkdir_p(File.dirname(at(relative)))
    File.write(at(relative), text)
  end

  # @param options [Hash]
  # @return [Dot::Agent::Copier::Summary]
  def copy(**) = Dot::Agent::Copier.new(paths:, reporter:, **).call

  # @param folder [String]
  # @return [Hash{String => String}] every file in it
  def files(folder) = Dir.glob("**/*", base: folder).select { File.file?(File.join(folder, it)) }.to_h { [it, File.read(File.join(folder, it))] }

  # @return [Dot::Agent::InstallRecord]
  def record = Dot::Agent::InstallRecord.load(paths)

  # @return [Dot::Agent::Removal::Plan]
  def plan = Dot::Agent::Removal::Plan.new(record:, backups: [], paths:, reporter:)

  it("is marked") { expect(record).to be_adopted(mine) }
  it("stays marked through more installs") { expect { 2.times { copy } }.not_to(change { record.adopted?(mine) }) }
  it("differs from one dota wrote") { expect(record).not_to be_adopted(at(".agents/skills/other")) }

  describe "when the profile no longer has it" do
    before { FileUtils.rm_rf(at("work/skills/mine")) }

    it "is moved to the backups whole, and that is said", :aggregate_failures do
      copy
      expect(File).not_to exist(mine)
      expect(backups.map { files(it) }).to eq([body])
      expect(output).to include("skills/mine: the profile no longer installs it, and dota did not write this copy, so it is saved as .backups/skills/mine.backup.on.")
    end

    it("stays in a dry run") { expect { copy(dry_run: true) }.not_to(change { files(at(".agents")) }) }
    it("is forgotten") { expect { copy }.to change { record.installed?(mine) }.to(false) }
  end

  describe "when one dota wrote is no longer in the profile" do
    before { FileUtils.rm_rf(at("work/skills/other")) }

    it "is deleted, as before", :aggregate_failures do
      copy
      expect(File).not_to exist(at(".agents/skills/other"))
      expect(backups).to be_empty
    end
  end

  describe "when its source changed and the run brings copies up to date" do
    before { write("work/skills/mine/SKILL.md", "newer\n") }

    it "follows the source, and is saved first", :aggregate_failures do
      copy(update: true)
      expect(files(mine)).to eq(body.merge("SKILL.md" => "newer\n"))
      expect(backups.map { files(it) }).to eq([body])
      expect(output).to include("skills/mine updated; dota did not write the old one, so it is saved as .backups/skills/mine.backup.on.")
    end

    it("is dota's from then on") { expect { copy(update: true) }.to change { record.adopted?(mine) }.to(false) }
    it("stays in a dry run") { expect { copy(update: true, dry_run: true) }.not_to(change { files(at(".agents")) }) }

    it("is left alone by a run that does not") { expect { copy }.not_to(change { files(at(".agents")) }) }
  end

  describe "when somebody edits a copy of dota's into what the source has become" do
    before do
      [".agents", "work"].each { write("#{it}/skills/other/SKILL.md", "better\n") }
      copy
    end

    it("is somebody's work, and marked") { expect(record).to be_adopted(at(".agents/skills/other")) }
  end

  describe "taking the installation off" do
    # @return [void]
    def erase = Dot::Agent::Removal::Eraser.new(plan:, paths:, reporter:).call

    it "moves it to the backups, and deletes what dota wrote", :aggregate_failures do
      erase
      expect(Dir.exist?(at(".agents/skills"))).to be(false)
      expect(backups.map { files(it) }).to eq([body])
      expect(output).to include("mine: dota did not write this copy, so it is saved as #{at(".agents/.backups/skills/mine.backup.on.")}")
    end

    it("leaves no record") { expect { erase }.to change { File.exist?(at(".agents/.dot-agent-installed.csv")) }.to(false) }

    it "leaves all of it when a file beside it changed", :aggregate_failures do
      write(".agents/skills/mine/notes/a.md", "edited\n")
      erase
      expect(files(mine)).to eq(body.merge("notes/a.md" => "edited\n"))
      expect(backups).to be_empty
    end

    it "leaves it when it changes after the list was made", :aggregate_failures do
      shown = plan
      write(".agents/skills/mine/new.md", "new\n")
      Dot::Agent::Removal::Eraser.new(plan: shown, paths:, reporter:).call
      expect(files(mine)).to eq(body.merge("new.md" => "new\n"))
      expect(output).to include("~/.agents/skills/mine/SKILL.md kept: dota did not write it")
    end
  end

  describe "the list of what a removal takes" do
    let(:profile) { instance_double(Dot::Agent::Removal::Profile, path: paths.profile, checkout: nil) }

    it "says why it stays when a file beside it changed" do
      write(".agents/skills/mine/notes/a.md", "edited\n")
      plan.show(profile)
      expect(output).to include("~/.agents/skills/mine/SKILL.md kept: dota did not write it", "~/.agents/skills/mine/notes/a.md kept: changed")
    end

    it("says that it is moved") { expect { plan.show(profile) }.to change { output }.to(include("~/.agents/skills/mine (moved to ~/.agents/.backups: dota did not write it)")) }
  end
end
