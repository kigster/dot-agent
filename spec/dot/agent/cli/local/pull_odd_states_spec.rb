# frozen_string_literal: true

require "fileutils"
require_relative "two_machines"

# What `dota local pull` meets in the files dota writes that dota itself
# never makes: a link, an executable file, a version that is only in git's
# index. And a `.git` that is not on the profile's volume.
RSpec.describe "dota local pull past what dota does not write", type: :aruba do
  subject(:command) { last_command_started }

  include_context "with a profile on two machines"

  let(:theirs_table) { table("bombe" => "7", "mine" => "1", "tidy" => "1") }

  before do
    write(other, path, theirs_table)
    share("Refresh there")
  end

  # @param message [String]
  # @return [void]
  def commit(message) = HermeticGit.commit_all(profile, message)

  # @param message [String] the last commit here
  # @param reason [String] what is wrong with the manifest, and where; `COMMIT` stands for the last commit but one
  shared_examples "a refusal that keeps the commit" do |message, reason|
    it "names the manifest and the reason, and changes nothing", :aggregate_failures do
      expect(pull).to include("yours change #{path} (#{reason.sub("COMMIT") { here("rev-parse", "--short=10", "HEAD^") }}, which dota never makes it). To put", "run: git -C #{profile} pull --rebase origin main")
      expect(command).to have_exit_status(78)
      expect([here("log", "-1", "--format=%s"), here("status", "--porcelain")]).to eq([message, ""])
    end
  end

  describe "with a link committed in place of the manifest" do
    before do
      FileUtils.rm(manifest)
      File.symlink("AGENTS.md", manifest)
      commit("Link the manifest")
    end

    it_behaves_like "a refusal that keeps the commit", "Link the manifest", "a link in your last commit"

    it { expect { pull }.not_to(change { File.readlink(manifest) }) }
  end

  describe "with the manifest made executable in a commit" do
    before do
      File.chmod(0o755, manifest)
      commit("Make the manifest executable")
    end

    it_behaves_like "a refusal that keeps the commit", "Make the manifest executable", "executable in your last commit"

    it { expect { pull }.not_to(change { File.stat(manifest).mode }) }
  end

  describe "with a link committed in place of the manifest, and taken back" do
    before do
      FileUtils.rm(manifest)
      File.symlink("AGENTS.md", manifest)
      commit("Link the manifest")
      FileUtils.rm(manifest)
      write(profile, path, table("lorenz" => "5", "mine" => "1", "tidy" => "1"))
      commit("Write it again")
    end

    it_behaves_like "a refusal that keeps the commit", "Write it again", "a link in commit COMMIT"
  end

  describe "with origin's manifest made executable, and rows committed here" do
    before do
      File.chmod(0o755, File.join(other, path))
      share("Make the manifest executable")
      write(profile, path, table("lorenz" => "5", "mine" => "1", "tidy" => "1"))
      commit("Refresh here")
    end

    it_behaves_like "a refusal that keeps the commit", "Refresh here", "executable at origin"
  end

  describe "with rows committed here only" do
    before do
      write(profile, path, table("lorenz" => "5", "mine" => "1", "tidy" => "1"))
      commit("Refresh here")
    end

    it "still merges them" do
      expect(pull).to include("merged your commits with origin's")
    end
  end

  describe "with the manifest made executable, and not committed" do
    before do
      write(profile, path, table("lorenz" => "5", "mine" => "1", "tidy" => "1"))
      File.chmod(0o755, manifest)
    end

    it "names it, and leaves it as it is", :aggregate_failures do
      expect(pull).to include("changes that are not committed: #{path} (executable, which dota never makes it); run `dota local commit` first")
      expect(command).to have_exit_status(78)
      expect([File.executable?(manifest), here("log", "-1", "--format=%s")]).to eq([true, "Install"])
    end
  end

  describe "with a folder in place of the manifest" do
    before do
      FileUtils.rm(manifest)
      write(profile, "#{path}/note.md", "a note\n")
    end

    it { expect(pull).to include("not committed: #{path} (a folder, which dota never makes it), #{path}/note.md;") }
  end

  describe "with a commit that takes back the mode of the one before" do
    before do
      File.chmod(0o755, manifest)
      commit("Make the manifest executable")
      File.chmod(0o644, manifest)
      commit("Take it back")
    end

    it_behaves_like "a refusal that keeps the commit", "Take it back", "executable in commit COMMIT"
  end

  # The mode is at origin too, so every pull past a new row meets it.
  describe "with the manifest executable at origin as well, and a row added here" do
    before do
      File.chmod(0o755, File.join(other, path))
      share("Make the manifest executable")
      here("pull", "--quiet")
      File.write(manifest, table("bombe" => "7", "lorenz" => "5", "mine" => "1", "tidy" => "1"))
    end

    it { expect(pull).to include("not committed: #{path} (executable in your last commit, which dota never makes it);") }
  end

  # Of an unmerged file, git's index holds the version both sides started
  # from. A row replaced here is only there, and nobody staged it.
  describe "with the manifest in a merge conflict" do
    before do
      FileUtils.rm(File.join(other, path))
      share("Delete the manifest")
      write(profile, path, table("lorenz" => "5", "mine" => "1", "tidy" => "2"))
      commit("Refresh here")
      HermeticGit.git(profile, "fetch", "--quiet", "origin")
      conflict
    end

    # `git merge` fails when it leaves a conflict, which HermeticGit takes for an error.
    #
    # @return [void]
    def conflict
      expect { here("merge", "--quiet", "origin/main") }.to raise_error(/CONFLICT/)
    end

    # @return [String] every version of every file that git's index holds
    def index = here("ls-files", "--stage")

    it "asks to resolve it, and names no command", :aggregate_failures do
      expect(pull).to include("your profile has unresolved merge conflicts: #{path}; resolve them first")
      expect(command.stderr).not_to match(/staged|restore|dota local commit/)
      expect(command).to have_exit_status(78)
    end

    it { expect { pull }.not_to(change { index }) }

    it "asks the same when another file is changed too" do
      write(profile, "context/note.md", "a note\n")
      expect(pull).to include("your profile has unresolved merge conflicts: #{path}; resolve them first")
    end

    it "pulls once it is resolved and committed" do
      here("add", path)
      here("commit", "--quiet", "-m", "Keep the manifest")
      pull
      expect(command).to have_exit_status(0)
    end
  end

  describe "with a row staged, and then taken out of the file" do
    let(:staged) { table("enigma" => "8", "mine" => "1", "tidy" => "1") }

    before do
      write(profile, path, staged)
      here("add", path)
      write(profile, path, table("lorenz" => "5", "mine" => "1", "tidy" => "1"))
    end

    it "says how to settle it, and keeps the index as it is", :aggregate_failures do
      expect(pull).to include("#{path} is staged with changes that are in neither the file nor your last commit", "git -C #{profile} restore --staged -- #{path}")
      expect(command).to have_exit_status(78)
      expect([here("show", ":#{path}"), here("log", "-1", "--format=%s")]).to eq([staged.chomp, "Install"])
    end

    it "pulls once it is committed" do
      here("commit", "--quiet", "-m", "Stage a row")
      expect(pull).to include("merged your commits with origin's")
    end

    # `dota local commit` stages every file as it is, which drops the row.
    it "says the same when a file of the person's is changed too", :aggregate_failures do
      write(profile, "context/note.md", "a note\n")
      expect(pull).to include("#{path} is staged with changes that are in neither the file nor your last commit")
      expect(command.stderr).not_to include("dota local commit")
      expect(here("show", ":#{path}")).to eq(staged.chomp)
    end

    it "gives a command that unstages it, and then pulls", :aggregate_failures do
      here(*pull[/unstage with `git -C \S+ ([^`]*)`/, 1].shellsplit)
      expect(pull).to include("#{path} changed here and at origin: kept what both added")
      expect(File.read(manifest)).to eq(table("bombe" => "7", "lorenz" => "5", "mine" => "1", "tidy" => "1"))
    end
  end

  describe "with a row staged, and another added to the file" do
    before do
      write(profile, path, table("enigma" => "8", "mine" => "1", "tidy" => "1"))
      here("add", path)
      write(profile, path, table("enigma" => "8", "lorenz" => "5", "mine" => "1", "tidy" => "1"))
    end

    it "keeps the rows of both" do
      pull
      expect(File.read(manifest)).to eq(table("bombe" => "7", "enigma" => "8", "lorenz" => "5", "mine" => "1", "tidy" => "1"))
    end
  end

  describe "with the manifest staged as executable, and the file not" do
    before do
      write(profile, path, table("lorenz" => "5", "mine" => "1", "tidy" => "1"))
      here("update-index", "--chmod=+x", path)
    end

    it "keeps the index as it is", :aggregate_failures do
      expect(pull).to include("#{path} is staged with changes that are in neither")
      expect(here("ls-files", "--stage", path)).to start_with("100755")
    end
  end

  describe "with the manifest executable both staged and in the file" do
    before do
      File.chmod(0o755, manifest)
      here("add", path)
    end

    it "names the mode, since the file holds all that is staged" do
      expect(pull).to include("not committed: #{path} (executable, which dota never makes it);")
    end
  end

  describe "with the change staged, and the file the same" do
    before do
      write(profile, path, table("lorenz" => "5", "mine" => "1", "tidy" => "1"))
      here("add", path)
    end

    it "keeps the rows of both" do
      pull
      expect(File.read(manifest)).to eq(table("bombe" => "7", "lorenz" => "5", "mine" => "1", "tidy" => "1"))
    end
  end

  # git's folder is somewhere a rename from the profile cannot reach.
  describe "with git's folder on another volume" do
    let(:volume) { "#{File.realpath(File.join(profile, ".git"))}/" }

    before do
      write(profile, path, table("lorenz" => "5", "mine" => "1", "tidy" => "1"))
      allow(File).to receive(:rename).and_wrap_original do |rename, from, to|
        raise Errno::EXDEV, "#{from} to #{to}" unless from.to_s.start_with?(volume) == to.to_s.start_with?(volume)

        rename.call(from, to)
      end
    end

    it "takes origin's commit, and keeps the rows of both", :aggregate_failures do
      expect(pull).to include("#{path} changed here and at origin: kept what both added")
      expect(command).to have_exit_status(0)
      expect([here("rev-parse", "HEAD"), File.read(manifest)]).to eq([theirs, table("bombe" => "7", "lorenz" => "5", "mine" => "1", "tidy" => "1")])
    end

    it "leaves nothing beside the manifest" do
      pull
      expect(here("status", "--porcelain", "--untracked-files=all")).to eq(" M #{path}")
    end
  end
end
