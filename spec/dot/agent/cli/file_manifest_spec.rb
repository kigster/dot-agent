# frozen_string_literal: true

require "digest"
require_relative "../checkout/profile_repository"

# What `dota install` and `dota refresh` do with the file manifest, and which
# of them touches a skill that is already there: real sources, a real profile
# repository, one scratch home per machine.
RSpec.describe "dota install, dota refresh and the file manifest", type: :aruba do
  let(:upstream) { expand_path("upstream") }
  let(:home) { expand_path("home") }
  let(:profile) { File.join(home, ".config/dot-agent/profile") }
  let(:manifest) { File.join(profile, "config/file-manifest.csv") }
  let(:configuration) do
    <<~YAML
      sources:
        - name: up
          type: skills
          repo: #{upstream}
        - name: private-skills
          type: skills
          local: src/skills
    YAML
  end

  before do
    ProfileRepository::ENVIRONMENT.each { |name, value| set_environment_variable(name, value) }
    use(home)
    install_profile(home, configuration)
    HermeticGit.git(profile, "init", "--quiet", "--initial-branch", "main")
    skill(File.join(profile, "src/skills"), "mine")
    File.write(File.join(profile, "context/about.md"), "about\n")
    FileUtils.mkdir_p(upstream)
    HermeticGit.git(upstream, "init", "--quiet", "--initial-branch", "main")
    publish("tidy")
  end

  # @param root [String] the home of the machine later commands run on
  # @return [void]
  def use(root)
    { "HOME" => root, "AGENTS_DIR" => File.join(root, ".agents"), "CLAUDE_DIR" => File.join(root, ".claude"),
      "DOT_AGENT_ROOT" => File.join(root, "work"), "CODEX_HOME" => File.join(root, ".codex"), "XDG_CONFIG_HOME" => File.join(root, ".config") }
      .each { |name, value| set_environment_variable(name, value) }
  end

  # @param folder [String]
  # @param name [String]
  # @param text [String]
  # @return [void]
  def skill(folder, name, text = "first")
    FileUtils.mkdir_p(File.join(folder, name))
    File.write(File.join(folder, name, "SKILL.md"), "---\nname: #{name}\n---\n#{text}\n")
  end

  # @param name [String]
  # @param text [String]
  # @return [void]
  def publish(name, text = "first")
    skill(File.join(upstream, "skills"), name, text)
    HermeticGit.commit_all(upstream, "Publish #{name}")
  end

  # @param arguments [String]
  # @return [String] what it said
  def dota(arguments)
    run_command_and_stop("dota #{arguments}", fail_on_error: false)
    last_command_started.stderr
  end

  # @param text [String]
  # @return [void]
  def configure(text) = File.write(File.join(profile, "config/configuration.yml"), text)

  # @param name [String]
  # @param root [String]
  # @return [String] the last line of an installed skill
  def installed(name, root: home) = File.readlines(File.join(root, ".agents/skills", name, "SKILL.md"), chomp: true).last

  # @param root [String]
  # @return [Array<String>]
  def skills_in(root = home) = Dir.children(File.join(root, ".agents/skills")).sort

  # @return [Array<String>] the skills the manifest lists
  def listed = File.read(manifest).scan(%r{^\.agents/skills/([^/]+)/}).flatten.uniq.sort

  # @return [String] the digest of a skill as it is upstream now
  def published(name = "tidy") = Digest::SHA256.file(File.join(upstream, "skills", name, "SKILL.md")).hexdigest

  describe "the first install" do
    let!(:output) { dota("install") }

    it { expect(skills_in).to eq(%w[mine tidy]) }

    it "lists every file, with its digest and source", :aggregate_failures do
      expect(File.read(manifest)).to start_with("path,sha256,source\n.agents/AGENTS.md,")
      expect(File.read(manifest)).to include(".agents/context/about.md,#{Digest::SHA256.hexdigest("about\n")},profile\n",
                                             ".agents/skills/tidy/SKILL.md,#{published},up\n")
      expect(File.read(manifest)).to match(%r{^\.agents/bin/setup-worktree,\h{64},dot-agent$})
    end

    it("lists no link") { expect(File.read(manifest)).not_to include(".claude") }
    it("warns of nothing") { expect(output).not_to include("not in the file manifest") }
    it("offers to commit it") { expect(output).to include("?? config/file-manifest.csv", "commit it with your profile") }

    it "changes nothing the second time", :aggregate_failures do
      expect { dota("install") }.not_to(change { [File.read(manifest), skills_in] })
      expect(last_command_started.stderr).not_to include("file manifest", "file-manifest.csv is updated")
    end
  end

  describe "a skill the manifest does not list" do
    before do
      dota("install")
      publish("fresh")
    end

    it "is installed and listed, with one warning that names its source", :aggregate_failures do
      expect(dota("install").scan("skills/fresh from up is not in the file manifest: installed all the same, and added").size).to eq(1)
      expect([skills_in, listed]).to eq([%w[fresh mine tidy], %w[fresh mine tidy]])
    end

    it "warns once: it is listed from then on" do
      dota("install")
      expect(dota("install")).not_to include("not in the file manifest")
    end

    it "is installed by refresh too", :aggregate_failures do
      expect(dota("refresh")).to include("skills/fresh from up is not in the file manifest")
      expect([skills_in, listed]).to eq([%w[fresh mine tidy], %w[fresh mine tidy]])
    end

    it "is listed when it is already here" do
      skill(File.join(home, ".agents/skills"), "fresh", "made by hand")
      expect(dota("install")).to include("skills/fresh from up is not in the file manifest: it is already here, and is added")
      expect([installed("fresh"), listed]).to eq(["made by hand", %w[fresh mine tidy]])
    end
  end

  describe "an installed skill whose source moved on" do
    before do
      dota("install")
      publish("tidy", "second")
    end

    it "is left as it is by install, and so is its row", :aggregate_failures do
      expect { dota("install") }.not_to(change { File.read(manifest) })
      expect(installed("tidy")).to eq("first")
    end

    it "is updated by refresh, and so is its row", :aggregate_failures do
      dota("refresh")
      expect(installed("tidy")).to eq("second")
      expect(File.read(manifest)).to include(".agents/skills/tidy/SKILL.md,#{published},up\n")
    end

    it "is updated by install --overwrite, with nothing to save", :aggregate_failures do
      dota("install --overwrite")
      expect(installed("tidy")).to eq("second")
      expect(File).not_to exist(File.join(home, ".agents/.backups/skills"))
    end

    describe "and that was edited here" do
      before { skill(File.join(home, ".agents/skills"), "tidy", "mine now") }

      it("is kept by install") { expect { dota("install") }.not_to(change { installed("tidy") }) }
      it("is kept by refresh") { expect { dota("refresh") }.not_to(change { installed("tidy") }) }

      it "is saved and replaced by install --overwrite", :aggregate_failures do
        dota("install --overwrite")
        expect(installed("tidy")).to eq("second")
        expect(File.read(Dir.glob(File.join(home, ".agents/.backups/skills/tidy.backup.on.*/SKILL.md")).first)).to end_with("mine now\n")
      end

      it "is said to differ, once, with what to do" do
        expect(dota("install").scan(%r{not what the file manifest lists: skills/tidy\. `dota refresh`.*`dota install --overwrite`}).size).to eq(1)
      end

      it "never reaches the shared manifest" do
        dota("install")
        dota("refresh")
        expect(File.read(manifest)).not_to include(Digest::SHA256.file(File.join(home, ".agents/skills/tidy/SKILL.md")).hexdigest)
      end
    end
  end

  # AGENTS.md and context/ are the profile's own words: they follow it.
  describe "the profile's own files" do
    before do
      dota("install")
      File.write(File.join(profile, "context/about.md"), "changed\n")
      File.write(File.join(profile, "config/AGENTS.md"), "# Personal\n\nnew rule\n")
    end

    it "follow the profile on install", :aggregate_failures do
      dota("install")
      expect(File.read(File.join(home, ".agents/context/about.md"))).to eq("changed\n")
      expect(File.read(File.join(home, ".agents/AGENTS.md"))).to end_with("new rule\n")
      expect(File.read(manifest)).to include(".agents/context/about.md,#{Digest::SHA256.hexdigest("changed\n")},profile\n",
                                             ".agents/AGENTS.md,#{Digest::SHA256.file(File.join(home, ".agents/AGENTS.md")).hexdigest},profile\n")
    end

    it "are left when they were edited here" do
      File.write(File.join(home, ".agents/context/about.md"), "edited here\n")
      dota("install")
      expect(File.read(File.join(home, ".agents/context/about.md"))).to eq("edited here\n")
    end

    it "lose their rows with their files" do
      FileUtils.rm_rf(File.join(profile, "context"))
      dota("install")
      expect(File.read(manifest)).not_to include(".agents/context/")
    end
  end

  # A skill in the profile's src/ is the profile's own too.
  describe "a skill the profile holds that changed on another machine" do
    let(:second) { expand_path("second") }
    let(:remote) { expand_path("profile.git") }
    let(:other) { File.join(second, ".config/dot-agent/profile") }

    before do
      File.write(File.join(profile, ".gitignore"), "config/configuration.schema.json\n")
      dota("install")
      HermeticGit.git(home, "init", "--quiet", "--bare", "--initial-branch", "main", remote)
      HermeticGit.git(profile, "remote", "add", "origin", remote)
      share("Start")
      use(second)
      dota("local clone #{remote}")
      dota("install")
      use(home)
      skill(File.join(profile, "src/skills"), "mine", "second")
      publish("tidy", "second")
      dota("install")
      share("Change a skill")
      use(second)
    end

    # @param message [String]
    # @return [void]
    def share(message)
      HermeticGit.commit_all(profile, message)
      HermeticGit.git(profile, "push", "--quiet", "-u", "origin", "HEAD")
    end

    # @return [String] what git says is not committed in the second machine's profile
    def dirt = HermeticGit.git(other, "status", "--porcelain")

    it("reaches ~/.agents on the first") { expect([installed("mine"), installed("tidy")]).to eq(%w[second first]) }

    it "reaches the second with pull and install, and leaves its profile clean", :aggregate_failures do
      expect(dirt).to eq("")
      dota("local pull")
      expect(dota("install")).not_to include("file manifest")
      expect([installed("mine", root: second), installed("tidy", root: second), dirt]).to eq(["second", "first", ""])
    end

    describe "and whose copy was edited there" do
      before do
        dota("local pull")
        skill(File.join(second, ".agents/skills"), "mine", "edited here")
      end

      it "is kept by install", :aggregate_failures do
        expect(dota("install")).to include("skills/mine differs from its source")
        expect([installed("mine", root: second), dirt]).to eq(["edited here", ""])
      end

      it "is replaced by install --overwrite" do
        dota("install --overwrite")
        expect(installed("mine", root: second)).to eq("second")
      end
    end
  end

  # The first machine is behind: the second refreshed, and committed the manifest.
  describe "two machines with one profile" do
    let(:second) { expand_path("second") }

    before do
      dota("install")
      FileUtils.mkdir_p(File.join(second, ".config/dot-agent"))
      FileUtils.cp_r(profile, File.join(second, ".config/dot-agent/profile"))
      publish("tidy", "second")
      use(second)
      dota("install")
      FileUtils.cp(File.join(second, ".config/dot-agent/profile/config/file-manifest.csv"), manifest)
      use(home)
    end

    it("installs what the configuration says on the second") { expect([skills_in(second), installed("tidy", root: second)]).to eq([%w[mine tidy], "second"]) }

    it "tells the first that it is behind, and leaves the manifest alone", :aggregate_failures do
      expect { dota("install") }.not_to(change { File.read(manifest) })
      expect(last_command_started.stderr).to include("not what the file manifest lists: skills/tidy")
    end

    it "is over once the first refreshes", :aggregate_failures do
      dota("refresh")
      expect(installed("tidy")).to eq("second")
      expect(dota("install")).not_to include("not what the file manifest lists")
    end

    it "writes one row per file again after a merge kept two" do
      File.write(manifest, ".agents/skills/tidy/SKILL.md,#{"0" * 64},up\n", mode: "a")
      dota("install")
      expect(File.readlines(manifest).grep(/tidy/)).to eq([".agents/skills/tidy/SKILL.md,#{published},up\n"])
    end
  end

  describe "when the configuration changes" do
    before { dota("install") }

    it "drops the rows of a source it no longer has" do
      configure(configuration.sub(/  - name: up.*(?=  - name: private)/m, ""))
      dota("install")
      expect([skills_in, listed]).to eq([%w[mine], %w[mine]])
    end

    it "drops the rows of a skill a filter leaves out" do
      configure(configuration.sub("#{upstream}\n", "#{upstream}\n    exclude_skills: /tidy/\n"))
      dota("install")
      expect([skills_in, listed]).to eq([%w[mine], %w[mine]])
    end

    it "keeps the rows of a source this machine could not fetch" do
      FileUtils.rm_rf([upstream, File.join(home, "work"), File.join(home, ".agents")])
      dota("install")
      expect([skills_in, listed]).to eq([%w[mine], %w[mine tidy]])
    end
  end

  describe "a run narrowed to some parts" do
    before do
      dota("install")
      File.write(File.join(profile, "context/about.md"), "changed\n")
      publish("fresh")
    end

    it "changes only their rows", :aggregate_failures do
      expect { dota("install --skills") }.not_to(change { File.readlines(manifest).grep_v(%r{/skills/}) })
      expect(listed).to eq(%w[fresh mine tidy])
    end
  end

  # An install made before the profile had a manifest.
  describe "skills installed before there was a manifest" do
    before do
      dota("install")
      File.delete(manifest)
      publish("tidy", "second")
    end

    it "are listed as they were installed" do
      expect(dota("install")).not_to include("not what the file manifest lists")
      expect(File.read(manifest)).to include(Digest::SHA256.file(File.join(home, ".agents/skills/tidy/SKILL.md")).hexdigest)
    end

    it "are listed as their source has them when they were edited" do
      skill(File.join(home, ".agents/skills"), "tidy", "mine now")
      dota("install")
      expect(File.read(manifest)).to include(published)
    end
  end

  describe "a dry run" do
    it "writes no manifest" do
      dota("install -n")
      expect([manifest, File.join(profile, ".gitattributes")].select { File.exist?(it) }).to be_empty
    end

    it "changes none" do
      dota("install")
      File.write(manifest, File.readlines(manifest).grep_v(/tidy/).join)
      expect { dota("install -n") }.not_to(change { File.read(manifest) })
      expect(last_command_started.stderr).to include("skills/tidy from up is not in the file manifest")
    end
  end

  describe "an install that stops half way" do
    before do
      FileUtils.mkdir_p(File.join(home, ".agents/skills"))
      File.chmod(0o500, File.join(home, ".agents/skills"))
      dota("install")
      File.chmod(0o700, File.join(home, ".agents/skills"))
    end

    it("writes no manifest") { expect([last_command_started.exit_status.zero?, File.exist?(manifest)]).to eq([false, false]) }

    it "is finished by the next" do
      dota("install")
      expect([skills_in, listed]).to eq([%w[mine tidy], %w[mine tidy]])
    end
  end

  describe "a manifest with a merge conflict" do
    before do
      dota("install")
      publish("tidy", "second")
      File.write(manifest, File.read(manifest).sub("path,sha256,source\n", "path,sha256,source\n<<<<<<< HEAD\n"))
    end

    # @return [String] the commit of the fetched source
    def fetched = HermeticGit.git(File.join(home, "work/.sources/up"), "rev-parse", "HEAD")

    %w[install refresh].each do |command|
      it "stops #{command} before anything is fetched", :aggregate_failures do
        expect { dota(command) }.not_to(change { fetched })
        expect(last_command_started).to have_exit_status(78)
        expect(last_command_started.stderr).to include("merge conflict")
      end
    end
  end

  describe "a machine whose ~/.agents is elsewhere" do
    before do
      set_environment_variable("AGENTS_DIR", expand_path("agents-elsewhere"))
      dota("install")
    end

    it("is listed as any other, since the list is shared") { expect(listed).to eq(%w[mine tidy]) }
    it("differs from it in nothing") { expect(dota("install")).not_to include("not what the file manifest lists") }
  end
end
