# frozen_string_literal: true

require "date"
require "digest"

RSpec::Matchers.define_negated_matcher :not_change, :change unless RSpec::Matchers.method_defined?(:not_change)

# Shipped files live under resources/, generated ones in a work dir.
# Every example builds a real tree in a temp directory and asserts on disk.
RSpec.describe Dot::Agent::Copier do
  subject(:summary) { copier.call }

  let(:copier) { described_class.new(paths:, reporter:, dry_run:, overwrite:, update:, selection:) }
  let(:dry_run) { false }
  let(:overwrite) { false }
  let(:update) { false }
  let(:selection) { Dot::Agent::Selection.everything }
  let(:tmp) { File.realpath(Dir.mktmpdir("copier")) }
  let(:home) { File.join(tmp, "home") }
  let(:gem_root) { File.join(tmp, "gem") }
  let(:sources) { File.join(tmp, "sources") }
  let(:paths) do
    Dot::Agent::Paths.new(resources: File.join(gem_root, "resources"), work: File.join(tmp, "work"),
                          agents: File.join(home, ".agents"), claude: File.join(home, ".claude"), home:)
  end
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:first_install) { described_class.new(paths:, reporter: Dot::Agent::Reporter.new(err: StringIO.new, color: false)).call }
  let(:output) { err.string }

  # One of everything the copy table names. skills/ is built as a link into a
  # source checkout, which is what the sources build does and the reason the
  # copy resolves links.
  before do
    write(paths.resources, "config/AGENTS.md", "# instructions\n")
    write(paths.profile, "context/about.md", "# reference\n")
    write(paths.resources, "bin/setup-worktree", "#!/usr/bin/env bash\n", mode: 0o755)
    write(gem_root, "exe/pr-review-labels", "#!/usr/bin/env ruby\n", mode: 0o755)
    write(sources, "create-plan/SKILL.md", "---\nname: create-plan\n---\n")
    write(paths.plugins, "a-bundle/plugin.json", "{}\n")
    FileUtils.mkdir_p(paths.skills)
    FileUtils.ln_s(File.join(sources, "create-plan"), File.join(paths.skills, "create-plan"))
  end

  after { FileUtils.rm_rf(tmp) }

  # @param root [String]
  # @param path [String] relative to root
  # @param body [String]
  # @param mode [Integer, nil]
  # @return [void]
  def write(root, path, body, mode: nil)
    full = File.join(root, path)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, body)
    File.chmod(mode, full) if mode
  end

  # @return [Exception, nil] what the copy raised, or nil
  def attempt
    copier.call
    nil
  rescue Dot::Agent::Error => e
    e
  end

  # @return [Array<String>] everything in ~/.agents now, relative to it
  def installed = Dir.glob("**/*", base: paths.agents, flags: File::FNM_DOTMATCH)

  # @return [Array<String>] every file in the install record, relative to ~/.agents
  def recorded = Dot::Agent::InstallRecord.load(paths).rows.map { it.path.delete_prefix(".agents/") }

  # @param path [String] relative to ~/.agents
  # @return [String]
  def agents_file(path) = File.join(paths.agents, path)

  describe "a first install" do
    its(:copied) { is_expected.to eq(5) }
    its(:existing) { is_expected.to eq(0) }
    its(:skipped) { is_expected.to eq(0) }
    its(:conflicts) { is_expected.to eq(0) }

    describe "the tree it leaves" do
      subject { installed }

      before { copier.call }

      it "flattens resources and the work dir into the layout Linker expects" do
        expect(installed).to include("AGENTS.md", "context/about.md",
                                     "skills/create-plan/SKILL.md", "plugins/a-bundle/plugin.json",
                                     "bin/setup-worktree", "bin/pr-review-labels")
      end

      it "resolves every symlink, so what it leaves needs no gem or work dir" do
        expect(installed.select { File.symlink?(agents_file(it)) }).to be_empty
      end
    end

    describe "pr-review-labels" do
      subject(:script) { agents_file("bin/pr-review-labels") }

      before { copier.call }

      it { is_expected.to(satisfy { File.executable?(it) && !File.symlink?(it) }) }
      it { expect(File.read(script)).to eq("#!/usr/bin/env ruby\n") }
    end

    describe "after the work dir and its sources are deleted" do
      subject { File.read(agents_file("skills/create-plan/SKILL.md")) }

      before do
        copier.call
        FileUtils.rm_rf([paths.work, sources])
      end

      it { is_expected.to include("create-plan") }
    end

    describe "the report" do
      subject { output }

      before { copier.call }

      it { is_expected.to include("copied 5   already there 0   skipped 0   conflicts 0") }
      it { is_expected.not_to include("Re-run with --overwrite") }
    end
  end

  describe "a second install" do
    before do
      first_install
      File.write(agents_file("AGENTS.md"), "edited by hand\n")
      File.write(agents_file("context/about.md"), "edited by hand\n")
    end

    its(:copied) { is_expected.to eq(0) }
    its(:existing) { is_expected.to eq(4) }
    its(:conflicts) { is_expected.to eq(2) }

    describe "what it leaves alone" do
      subject { [agents_file("AGENTS.md"), agents_file("context/about.md")].map { File.read(it) } }

      before { copier.call }

      it { is_expected.to all(eq("edited by hand\n")) }
    end

    describe "the report" do
      subject { output }

      before { copier.call }

      it { is_expected.to include("AGENTS.md already there, pass --overwrite to replace it") }
      it { is_expected.to include("context nothing new, 1 already there") }
      it { is_expected.to include("Edited or hand-made items were left alone") }
    end
  end

  describe "a second install that brings new items" do
    before do
      first_install
      write(paths.profile, "context/new.md", "# more context\n")
      write(paths.skills, "fresh-skill/SKILL.md", "---\nname: fresh-skill\n---\n")
    end

    its(:copied) { is_expected.to eq(2) }

    describe "the tree it leaves" do
      subject { installed }

      before { copier.call }

      it { is_expected.to include("context/new.md", "skills/fresh-skill/SKILL.md") }
    end

    describe "the report" do
      subject { output }

      before { copier.call }

      it { is_expected.to include("context/new.md new", "skills/fresh-skill new") }
      it { is_expected.to include("context 1 new, skipped 1 already there") }
      it { is_expected.not_to include("context/about.md") }
    end

    describe "when it is a dry run" do
      subject { installed }

      let(:dry_run) { true }

      before { copier.call }

      it { is_expected.not_to include("context/new.md") }
      it { expect(output).to include("context/new.md new") }
    end
  end

  # A skill the profile no longer installs leaves ~/.agents/skills on the
  # next run, unless someone edited the copy after dot-agent made it.
  describe "a second install after the profile dropped a skill" do
    before do
      write(sources, "spare/SKILL.md", "---\nname: spare\n---\n")
      FileUtils.ln_s(File.join(sources, "spare"), File.join(paths.skills, "spare"))
      first_install
      FileUtils.rm(File.join(paths.skills, "spare"))
    end

    its(:removed) { is_expected.to eq(1) }

    describe "the tree it leaves" do
      before { copier.call }

      it { expect(installed).not_to include("skills/spare") }
      it { expect(installed).to include("skills/create-plan/SKILL.md") }
      it { expect(output).to include("skills/spare removed: the profile no longer installs it") }
      it { expect(recorded.grep(/skills/)).to eq(%w[skills/create-plan/SKILL.md]) }
    end

    describe "when it is a dry run" do
      let(:dry_run) { true }

      before { copier.call }

      it { expect(installed).to include("skills/spare/SKILL.md") }
      it { expect(output).to include("skills/spare removed") }
    end

    describe "when the copy was edited" do
      before do
        File.write(agents_file("skills/spare/SKILL.md"), "mine now\n")
        copier.call
      end

      it { expect(File.read(agents_file("skills/spare/SKILL.md"))).to eq("mine now\n") }
      it { expect(output).to include("skills/spare is no longer installed but was edited after dot-agent copied it, left alone") }

      it "forgets it, so the next run does not ask again" do
        expect(recorded.grep(/spare/)).to be_empty
      end
    end
  end

  describe "a second install with nothing changed" do
    before { first_install }

    its(:conflicts) { is_expected.to eq(0) }

    it "says AGENTS.md is current" do
      summary
      expect(output).to include("AGENTS.md already up to date")
    end

    it "suggests no --overwrite, which would change nothing" do
      summary
      expect(output).not_to include("--overwrite")
    end
  end

  # The profile's half of AGENTS.md changed: a file still as the last run
  # wrote it is brought up to date, and one edited by hand is not.
  describe "a second install after the profile's instructions changed" do
    before do
      first_install
      write(paths.profile, "config/AGENTS.md", "# Personal\n\nnew rule\n")
    end

    its(:copied) { is_expected.to eq(1) }
    its(:conflicts) { is_expected.to eq(0) }

    it "installs the new text" do
      summary
      expect(File.read(agents_file("AGENTS.md"))).to eq("# instructions\n\n# Personal\n\nnew rule\n")
    end

    it "saves no backup of a file nobody edited" do
      summary
      expect(Dir.glob(agents_file("AGENTS.md.backup.on.*"))).to be_empty
    end

    it "does not claim it held edits" do
      summary
      expect(output).not_to include("held edits")
    end

    describe "when the installed file was edited" do
      before { File.write(agents_file("AGENTS.md"), "edited by hand\n") }

      its(:conflicts) { is_expected.to eq(1) }

      it "leaves it" do
        summary
        expect(File.read(agents_file("AGENTS.md"))).to eq("edited by hand\n")
      end
    end
  end

  # Item by item, never the whole folder. `install` leaves an installed skill
  # as it is; `refresh` updates what dot-agent copied and nobody touched, and
  # leaves anything else; --overwrite replaces that too, saved aside first.
  describe "a second install after a source changed a skill" do
    before do
      first_install
      write(sources, "create-plan/SKILL.md", "newer\n")
    end

    its(:copied) { is_expected.to eq(0) }
    its(:conflicts) { is_expected.to eq(0) }

    it "leaves it as it is" do
      expect { summary }.not_to(change { File.read(agents_file("skills/create-plan/SKILL.md")) })
    end
  end

  describe "a refresh after a source changed a skill" do
    let(:update) { true }

    before do
      first_install
      write(sources, "create-plan/SKILL.md", "---\nname: create-plan\n---\nnewer\n")
    end

    its(:copied) { is_expected.to eq(1) }

    it "updates dot-agent's unedited copy" do
      summary
      expect(File.read(agents_file("skills/create-plan/SKILL.md"))).to end_with("newer\n")
    end

    it "says so" do
      summary
      expect(output).to include("skills/create-plan updated")
    end

    describe "when the copy was edited" do
      before { File.write(agents_file("skills/create-plan/SKILL.md"), "mine\n") }

      its(:conflicts) { is_expected.to eq(1) }

      it "leaves the edit" do
        summary
        expect(File.read(agents_file("skills/create-plan/SKILL.md"))).to eq("mine\n")
      end
    end

    describe "when the copy was edited and --overwrite is given" do
      let(:overwrite) { true }
      let(:backup) { File.join(paths.agents, ".backups", "skills", "create-plan.backup.on.#{Date.today.iso8601}") }

      before { File.write(agents_file("skills/create-plan/SKILL.md"), "mine\n") }

      it "installs the source's copy" do
        summary
        expect(File.read(agents_file("skills/create-plan/SKILL.md"))).to end_with("newer\n")
      end

      it "saves the edit outside the folder agents read" do
        summary
        expect(File.read(File.join(backup, "SKILL.md"))).to eq("mine\n")
      end
    end
  end

  describe "the profile's context after it changed" do
    before do
      first_install
      write(paths.profile, "context/about.md", "# newer\n")
      summary
    end

    it { expect(File.read(agents_file("context/about.md"))).to eq("# newer\n") }
  end

  describe "--overwrite with something dot-agent did not put there" do
    let(:overwrite) { true }

    before do
      first_install
      write(paths.agents, "skills/handmade/SKILL.md", "mine\n")
      write(paths.agents, "context/mine.md", "mine\n")
      summary
    end

    it("keeps a hand-made skill") { expect(File.read(agents_file("skills/handmade/SKILL.md"))).to eq("mine\n") }
    it("keeps hand-made context") { expect(File.read(agents_file("context/mine.md"))).to eq("mine\n") }
  end

  describe "--overwrite where a file stands in for a folder" do
    let(:overwrite) { true }

    before do
      write(paths.agents, "context", "a file, not a folder\n")
      summary
    end

    it { expect(File).to be_directory(agents_file("context")) }
    it("saves the file first") { expect(File.read(agents_file(".backups/context/context.backup.on.#{Date.today.iso8601}"))).to eq("a file, not a folder\n") }
  end

  # A copy lands under a hidden scratch name and is renamed into place only
  # when complete: an agent never loads half a skill.
  describe "a skill that cannot be copied whole" do
    before { File.symlink(".", File.join(sources, "create-plan", "self")) }

    it { expect(attempt).to be_a(Dot::Agent::Error) }

    it "leaves no part of it in ~/.agents/skills" do
      attempt
      expect(Dir.children(agents_file("skills"))).to be_empty
    end

    describe "when an earlier copy is installed" do
      before do
        File.unlink(File.join(sources, "create-plan", "self"))
        first_install
        write(sources, "create-plan/SKILL.md", "newer\n")
        File.symlink(".", File.join(sources, "create-plan", "self"))
        attempt
      end

      it { expect(File.read(agents_file("skills/create-plan/SKILL.md"))).to eq("---\nname: create-plan\n---\n") }
      it { expect(Dir.children(agents_file("skills"))).to eq(%w[create-plan]) }
    end
  end

  # A run killed mid-copy leaves its scratch folder behind, under a name
  # with that run's pid; the next copy of the same item sweeps it away.
  describe "a scratch copy an earlier run left behind" do
    before do
      write(paths.agents, "skills/.create-plan.dot-agent-999999999/SKILL.md", "half\n")
      summary
    end

    it { expect(Dir.children(agents_file("skills"))).to eq(%w[create-plan]) }
  end

  # Killed after the new copy was in place, a run leaves the old one, and the
  # next run finds the skill current.
  describe "what runs that stopped left behind" do
    let(:left) { %w[.create-plan.dot-agent-999999999-replaced .gone.dot-agent-999999999] }
    let(:running) { ".other.dot-agent-#{Process.ppid}" }

    before do
      first_install
      [*left, running, ".mine.dot-agent-notes"].each { write(paths.agents, "skills/#{it}/SKILL.md", "old\n") }
    end

    it "is cleared away, but not what a live run is using, or anything else" do
      summary
      expect(Dir.children(agents_file("skills"))).to contain_exactly("create-plan", running, ".mine.dot-agent-notes")
    end

    describe "in a dry run" do
      let(:dry_run) { true }

      it { expect { summary }.not_to(change { installed }) }
    end
  end

  # A link where a folder goes may be the only way back to what it named:
  # --overwrite moves it aside rather than deleting it.
  describe "--overwrite where a link stands in for a folder" do
    let(:overwrite) { true }
    let(:elsewhere) { File.join(tmp, "elsewhere") }

    before do
      write(elsewhere, "mine.md", "mine\n")
      FileUtils.mkdir_p(paths.agents)
      File.symlink(elsewhere, agents_file("context"))
      summary
    end

    it { expect(File).not_to be_symlink(agents_file("context")) }
    it("saves the link") { expect(File.readlink(agents_file(".backups/context/context.backup.on.#{Date.today.iso8601}"))).to eq(elsewhere) }
    it("leaves what it named") { expect(File.read(File.join(elsewhere, "mine.md"))).to eq("mine\n") }
  end

  # Identical files are not enough to call a folder dot-agent's: a clone
  # the user made carries a .git the copy never writes, and adopting it would
  # let a later update or retirement delete that history.
  describe "a hand-made clone identical to its source" do
    let(:clone_git) { agents_file("skills/create-plan/.git/HEAD") }

    before do
      write(paths.agents, "skills/create-plan/SKILL.md", "---\nname: create-plan\n---\n")
      write(paths.agents, "skills/create-plan/.git/HEAD", "ref: refs/heads/main\n")
      summary
      write(sources, "create-plan/SKILL.md", "newer\n")
      described_class.new(paths:, reporter:).call
    end

    it("keeps its .git") { expect(File.read(clone_git)).to eq("ref: refs/heads/main\n") }
    it("keeps its files") { expect(File.read(agents_file("skills/create-plan/SKILL.md"))).to eq("---\nname: create-plan\n---\n") }
  end

  describe "--overwrite where a folder stands in for AGENTS.md" do
    let(:overwrite) { true }

    before do
      write(paths.agents, "AGENTS.md/precious.txt", "mine\n")
      summary
    end

    it { expect(File.read(agents_file("AGENTS.md"))).to eq("# instructions\n") }
    it("saves the folder first") { expect(File.read(agents_file(".backups/AGENTS.md/AGENTS.md.backup.on.#{Date.today.iso8601}/precious.txt"))).to eq("mine\n") }
  end

  describe "a skill whose source holds a .git directory" do
    before do
      write(sources, "create-plan/.git/HEAD", "ref: refs/heads/main\n")
      summary
    end

    it { expect(File).not_to exist(agents_file("skills/create-plan/.git")) }
  end

  # The record is the only thing that lets a run replace or remove a copy.
  describe "the install record" do
    let(:record_file) { agents_file(".dot-agent-installed.csv") }

    # @param line [String] a row to add
    # @return [void]
    def add_to_record(line) = File.write(record_file, "#{line}\n", mode: "a")

    describe "after a first install" do
      before { summary }

      it "has every file the copy wrote, and no other" do
        expect(recorded).to eq(installed.select { File.file?(agents_file(it)) }.sort - [".dot-agent-installed.csv"])
      end

      it { expect(File.read(record_file)).to include(".agents/AGENTS.md,file,#{Digest::SHA256.hexdigest("# instructions\n")},,dota\n") }
    end

    describe "after a dry run that would change things" do
      let(:dry_run) { true }

      before do
        first_install
        write(sources, "create-plan/SKILL.md", "newer\n")
        FileUtils.rm_rf(File.join(paths.plugins, "a-bundle"))
      end

      it { expect { summary }.not_to(change { File.read(record_file) }) }
    end

    describe "after a run narrowed to some parts" do
      let(:update) { true }
      let(:selection) { Dot::Agent::Selection.only(:skills) }

      before do
        first_install
        write(sources, "create-plan/SKILL.md", "newer\n")
        add_to_record(".claude/skills,link,,../.agents/skills,")
      end

      it("keeps the entries of the others, links included") { expect { summary }.not_to(change { File.readlines(record_file).grep_v(/create-plan/) }) }
      it("updates its own") { expect { summary }.to(change { File.readlines(record_file).grep(/create-plan/) }) }
    end

    describe "for an edited copy" do
      before do
        first_install
        File.write(agents_file("skills/create-plan/SKILL.md"), "mine\n")
      end

      it("keeps the digest of what was installed") { expect { summary }.not_to(change { File.read(record_file) }) }
    end

    describe "when a copy fails half way" do
      before do
        FileUtils.ln_s(File.join(sources, "gone"), File.join(paths.skills, "gone"))
        attempt
      end

      it("has what was copied before") { expect(recorded).to include("AGENTS.md", "skills/create-plan/SKILL.md") }

      it "lets the next run finish, with no conflict" do
        FileUtils.rm(File.join(paths.skills, "gone"))
        expect(copier.call.conflicts).to eq(0)
      end
    end

    # A run killed outright (power, SIGKILL) records nothing of the folder it
    # was in; the next one finds the copy equal to its source and records it.
    describe "when a run was killed before it recorded a copy" do
      before do
        first_install
        File.write(record_file, File.readlines(record_file).grep_v(/create-plan/).join)
        described_class.new(paths:, reporter:).call
        write(sources, "create-plan/SKILL.md", "newer\n")
      end

      its(:conflicts) { is_expected.to eq(0) }
    end

    # A run killed outright runs no cleanup: what it saved on the way is all there is.
    describe "while the run is still going" do
      let(:seen) { {} }

      before do
        allow(reporter).to(receive(:ok).and_wrap_original { |original, line| original.call(line).tap { seen[line.split.first] = recorded } })
        summary
      end

      it { expect(seen["plugins"]).to include("skills/create-plan/SKILL.md") }
    end

    describe "naming a path outside ~/.agents" do
      before do
        first_install
        add_to_record(".agents/skills/../../.ssh/id,file,#{"a" * 64},")
      end

      it { expect { summary }.to raise_error(Dot::Agent::ConfigError, /dot-agent-installed\.csv is not an install record/) }
      it("touches nothing") { expect { attempt }.not_to(change { installed }) }
    end

    describe "of a skill somebody added a file to" do
      let(:update) { true }

      before do
        first_install
        write(paths.agents, "skills/create-plan/NOTES.md", "mine\n")
        write(sources, "create-plan/SKILL.md", "newer\n")
      end

      its(:conflicts) { is_expected.to eq(1) }

      it "keeps the added file, and the skill as it is" do
        summary
        expect(Dir.children(agents_file("skills/create-plan")).sort).to eq(%w[NOTES.md SKILL.md])
      end
    end

    # What a run killed while it erased or replaced a copy leaves is hidden,
    # and never half a skill under its own name.
    describe "after a run was killed while it erased a retired skill" do
      before do
        write(sources, "spare/SKILL.md", "spare\n")
        FileUtils.ln_s(File.join(sources, "spare"), File.join(paths.skills, "spare"))
        first_install
        FileUtils.rm(File.join(paths.skills, "spare"))
        FileUtils.mv(agents_file("skills/spare"), agents_file("skills/.spare.dot-agent-999999999"))
        summary
      end

      it { expect(Dir.children(agents_file("skills"))).to eq(%w[create-plan]) }
      it { expect(recorded.grep(/spare/)).to be_empty }
    end

    describe "of a skill with a file name it cannot hold" do
      before do
        write(sources, "create-plan/two\nlines.md", "x\n")
        summary
      end

      it { expect(recorded.grep(/create-plan/)).to be_empty }
      it { expect(output).to include("skills/create-plan holds a name the install record cannot keep; dota will not update or remove it") }
      it("can be read by the next run") { expect { copier.call }.not_to raise_error }
    end
  end

  describe "a skill someone put in ~/.agents/skills by hand" do
    before do
      first_install
      write(paths.agents, "skills/handmade/SKILL.md", "mine\n")
      copier.call
    end

    it("is never taken back") { expect(File.read(agents_file("skills/handmade/SKILL.md"))).to eq("mine\n") }
  end

  describe "profile instructions that replace a generic section" do
    before do
      write(paths.resources, "config/AGENTS.md", "# instructions\n\n## Tone\n\nterse\n")
      write(paths.profile, "config/AGENTS.md", "# Personal\n\n## Tone\n\nwarm\n")
      copier.call
    end

    it { expect(File.read(agents_file("AGENTS.md"))).to eq("# instructions\n\n# Personal\n\n## Tone\n\nwarm\n") }
    it { expect(output).to include('AGENTS.md: the profile\'s "Tone" section replaces the generic one') }
  end

  describe "a second install, with overwrite" do
    let(:overwrite) { true }

    before do
      first_install
      File.write(agents_file("context/about.md"), "edited by hand\n")
    end

    its(:copied) { is_expected.to eq(2) }
    its(:existing) { is_expected.to eq(4) }

    describe "what it replaces" do
      subject { File.read(agents_file("context/about.md")) }

      before { copier.call }

      it { is_expected.to eq("# reference\n") }
      it("saves the edit first") { expect(File.read(agents_file(".backups/context/about.md.backup.on.#{Date.today.iso8601}"))).to eq("edited by hand\n") }
    end
  end

  # --overwrite replaces an edited AGENTS.md, but only after saving it aside
  # under the dated name the link step uses for its backups.
  describe "a second install, with overwrite, over an edited AGENTS.md" do
    let(:overwrite) { true }
    let(:saved) { agents_file("AGENTS.md.backup.on.#{Date.today.iso8601}") }

    before do
      first_install
      File.write(agents_file("AGENTS.md"), "edited by hand\n")
    end

    it "saves the edits, then installs the shipped file" do
      copier.call
      expect([File.read(saved), File.read(agents_file("AGENTS.md"))]).to eq(["edited by hand\n", "# instructions\n"])
      expect(output).to include("AGENTS.md held edits, saved as AGENTS.md.backup.on.")
    end

    describe "when a backup from today is already there" do
      before { File.write(saved, "first\n") }

      it { expect { copier.call }.to change { File.exist?("#{saved}-2") }.from(false).to(true) }
    end

    describe "when it is a dry run" do
      let(:dry_run) { true }

      it { expect { copier.call }.not_to(change { File.read(agents_file("AGENTS.md")) }) }
      it { expect { copier.call }.not_to(change { File.exist?(saved) }) }
    end
  end

  describe "a second install, with overwrite, over an unedited AGENTS.md" do
    let(:overwrite) { true }

    before { first_install }

    it { expect { copier.call }.not_to(change { Dir.glob(agents_file("AGENTS.md.backup.on.*")) }) }
  end

  describe "a dry run on a fresh machine" do
    let(:dry_run) { true }

    its(:copied) { is_expected.to eq(5) }

    it "writes nothing at all" do
      expect { summary }.not_to(change { File.exist?(home) })
    end

    it "says so" do
      summary
      expect(output).to include("dry run: nothing will be written")
    end
  end

  describe "narrowing the copy" do
    subject { Dir.children(paths.agents).reject { it.start_with?(".") }.sort }

    before { copier.call }

    describe "when only plugins" do
      let(:selection) { Dot::Agent::Selection.only(:plugins) }

      it { is_expected.to eq(%w[plugins]) }
    end

    describe "when skills and plugins" do
      let(:selection) { Dot::Agent::Selection.only(:skills, :plugins) }

      it { is_expected.to eq(%w[plugins skills]) }
    end

    describe "when only plugins and no skills were built" do
      let(:selection) { Dot::Agent::Selection.only(:plugins) }

      before { FileUtils.rm_rf(paths.skills) }

      it { is_expected.to eq(%w[plugins]) }
    end

    describe "when only AGENTS.md and no skills were built" do
      let(:selection) { Dot::Agent::Selection.only(:agents_md) }

      before { FileUtils.rm_rf(paths.skills) }

      it { is_expected.to eq(%w[AGENTS.md]) }
    end

    describe "when everything except skills" do
      let(:selection) { Dot::Agent::Selection.except(:skills) }

      it { is_expected.to eq(%w[AGENTS.md bin context plugins]) }
    end

    describe "when everything except AGENTS.md" do
      let(:selection) { Dot::Agent::Selection.except(:agents_md) }

      it { is_expected.to eq(%w[bin context plugins skills]) }
    end
  end

  describe "when the build produced no skills" do
    before { FileUtils.rm_rf(paths.skills) }

    it { expect { summary }.to raise_error(described_class::NotBuilt, "no skills/ to copy") }
    it { expect(described_class::NotBuilt.new.exit_code).to eq(70) }

    it "stops before writing anything" do
      expect { summary }.to raise_error(described_class::NotBuilt).and(not_change { File.exist?(home) })
    end

    it "says why" do
      expect { summary }.to raise_error(described_class::NotBuilt)
      expect(output).to include("generated from the profile's configuration")
    end

    describe "when it is a dry run" do
      let(:dry_run) { true }

      its(:skipped) { is_expected.to eq(1) }
    end
  end

  describe "when the build produced no plugins" do
    before { FileUtils.rm_rf(paths.plugins) }

    its(:skipped) { is_expected.to eq(1) }
    its(:copied) { is_expected.to eq(4) }

    it "warns that nothing builds one, rather than shrugging" do
      summary
      expect(output).to include("plugins not built: nothing configured installs one")
    end
  end

  describe "when the gem ships no context" do
    before { FileUtils.rm_rf(File.join(paths.profile, "context")) }

    its(:skipped) { is_expected.to eq(1) }

    it "notes it as not shipped" do
      summary
      expect(output).to include("context nothing to install")
    end
  end

  describe "when a skill is a dangling link" do
    before { FileUtils.ln_s(File.join(sources, "gone"), File.join(paths.skills, "gone")) }

    it "copies the rest and says so" do
      summary
      expect(output).to include("skills/gone: its source could not supply it in this run; what was installed before stays")
      expect(File).to exist(agents_file("skills/create-plan/SKILL.md"))
    end
  end

  # A symlinked ~/.agents is never replaced by a directory without --overwrite,
  # because the link may point at the only copy of what it holds.
  describe "when ~/.agents is a symlink" do
    before do
      FileUtils.mkdir_p([home, File.join(tmp, "checkout")])
      FileUtils.ln_s(File.join(tmp, "checkout"), paths.agents)
    end

    it { expect { summary }.to raise_error(described_class::LinkedHome, /is a symlink to/) }
    it { expect(described_class::LinkedHome.new.exit_code).to eq(65) }

    it "leaves the link where it is" do
      expect { summary }.to raise_error(described_class::LinkedHome).and(not_change { File.symlink?(paths.agents) })
    end

    describe "when overwriting" do
      subject { File.ftype(paths.agents) }

      let(:overwrite) { true }

      before { copier.call }

      it { is_expected.to eq("directory") }
    end
  end

  describe Dot::Agent::Copier::PathHint do
    subject(:hint) { described_class.new(paths:, reporter:, path:).call }

    describe "when ~/.agents/bin is not on PATH" do
      let(:path) { "/usr/bin:/bin" }

      it "says how to put it there" do
        hint
        expect(output).to include("Not on PATH", %(export PATH="$HOME/.agents/bin:$PATH"))
      end
    end

    describe "when it already is" do
      let(:path) { "#{paths.agents}/bin:/usr/bin" }

      it "says nothing" do
        hint
        expect(output).to be_empty
      end
    end
  end
end
