# frozen_string_literal: true

require "digest"
require "shellwords"
require "yaml"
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

  # Changes a skill upstream and has the profile record that commit, as if
  # another machine had refreshed and this one had pulled.
  #
  # @return [void]
  def receive(...)
    publish(...)
    record_newest
  end

  # @return [void]
  def record_newest
    commit = HermeticGit.git(upstream, "rev-parse", "HEAD").chomp
    File.write(File.join(profile, "config/source-commits.csv"), "source,repo,commit,recorded_at\nup,#{upstream},#{commit},2026-01-01T00:00:00Z\n")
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
  # @return [Array<String>] the skills the profile's sources installed
  def skills_in(root = home) = (Dir.children(File.join(root, ".agents/skills")) - Dot::Agent::OwnSkills::NAMES).sort

  # @return [Array<String>] the skills the manifest lists
  def listed = File.read(manifest).scan(%r{^\.agents/skills/([^/]+)/}).flatten.uniq.sort

  # @return [String] the digest of a skill as it is upstream now
  def published(name = "tidy") = Digest::SHA256.file(File.join(upstream, "skills", name, "SKILL.md")).hexdigest

  describe "the first install" do
    let!(:output) { dota("install") }

    it "lists every file, with its digest and source, lists no link, warns of nothing", :aggregate_failures do
      expect(skills_in).to eq(%w[mine tidy])
      expect(File.read(manifest)).to start_with("path,sha256,source\n.agents/AGENTS.md,")
      expect(File.read(manifest)).to include(".agents/context/about.md,#{Digest::SHA256.hexdigest("about\n")},profile\n",
                                             ".agents/skills/tidy/SKILL.md,#{published},up\n")
      expect(File.read(manifest)).to match(%r{^\.agents/bin/setup-worktree,\h{64},dot-agent$})
      expect(File.read(manifest)).not_to include(".claude")
      expect(output).not_to include("not in the file manifest")
      # offers to commit it
      expect(output).to include("?? config/file-manifest.csv", "`dota local commit` commits it")
    end

    it "changes nothing the second time", :aggregate_failures do
      expect { dota("install") }.not_to(change { [File.read(manifest), skills_in] })
      expect(last_command_started.stderr).not_to include("file manifest", "file-manifest.csv is updated")
    end
  end

  describe "a skill the manifest does not list" do
    before do
      dota("install")
      receive("fresh")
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
      receive("tidy", "second")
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
        expect(dota("install").scan(%r{not what the file manifest lists: skills/tidy\. `dota install --overwrite`}).size).to eq(1)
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

  # Machines need not agree: whoever writes last must not undo the other for ever.
  describe "two machines that take turns" do
    let(:second) { expand_path("second") }
    let(:remote) { expand_path("profile.git") }
    let(:other) { File.join(second, ".config/dot-agent/profile") }
    let(:extra) { "" }
    let(:configuration) { "#{super()}#{extra}" }

    before do
      File.write(File.join(profile, ".gitignore"), "config/configuration.schema.json\n.DS_Store\n")
      HermeticGit.git(home, "init", "--quiet", "--bare", "--initial-branch", "main", remote)
      HermeticGit.git(profile, "remote", "add", "origin", remote)
      HermeticGit.commit_all(profile)
      HermeticGit.git(profile, "push", "--quiet", "-u", "origin", "HEAD")
      use(second)
      dota("local clone #{remote}")
    end

    # @param root [String] whose turn it is
    # @param flags [String] of the install
    # @return [String] the commit the remote has afterwards
    def turn(root, flags = "-y")
      use(root)
      dota("local pull")
      dota("install #{flags}")
      HermeticGit.git(remote, "rev-parse", "HEAD")
    end

    # @return [Array<String>] the commit after each of six turns
    def turns = Array.new(3) { [turn(home), turn(second)] }.flatten

    # Settled once each has had its turn, and with nothing left to commit.
    shared_examples "machines that settle" do
      it "changes nothing after one round", :aggregate_failures do
        expect(turns.drop(1).uniq.size).to eq(1)
        expect([profile, other].map { HermeticGit.git(it, "status", "--porcelain") }).to eq(["", ""])
      end
    end

    describe "with the same of everything" do
      it_behaves_like "machines that settle"
    end

    describe "with two versions of the gem" do
      let(:extra) { "  - name: bundled\n    type: skills\n    bundled: true\n    include_skills: /\\A(markdown-conventions|only-newer|pr-review-cycle)\\z/\n" }
      let(:newer) { expand_path("newer/resources") }

      before do
        FileUtils.mkdir_p(File.dirname(newer))
        root = File.expand_path("../../../..", __dir__)
        %w[resources exe].each { FileUtils.cp_r(File.join(root, it), File.dirname(newer)) }
        %w[config/AGENTS.md bin/setup-worktree skills/pr-review-cycle/SKILL.md].each { File.write(File.join(newer, it), "\n# newer\n", mode: "a") }
        skill(File.join(newer, "skills"), "only-newer")
        FileUtils.rm_rf(File.join(newer, "skills/markdown-conventions"))
        File.write(File.join(newer, "bin/only-newer"), "#!/bin/sh\n")
        File.delete(File.join(newer, "bin/create-worktree"))
      end

      # @param root [String]
      # @return [void]
      def use(root)
        super
        root == second ? set_environment_variable("DOT_AGENT_RESOURCES", newer) : delete_environment_variable("DOT_AGENT_RESOURCES")
      end

      it_behaves_like "machines that settle"

      it "says what differs, and that refresh is not the answer", :aggregate_failures do
        turns
        use(home)
        output = dota("install")
        expect(output).to match(/not what the file manifest lists: AGENTS\.md, .*Another machine has another version of dot-agent/)
        expect(output).not_to include("already installed, and not what")
      end
    end

    describe "with a command that makes something else on each" do
      let(:script) { "mkdir -p .agents/skills/made && printf '%s' \"$HOME\" > .agents/skills/made/SKILL.md" }
      let(:extra) { YAML.dump([{ "name" => "made", "type" => "command", "install" => "sh -c #{script.shellescape}" }]).delete_prefix("---\n").gsub(/^/, "  ") }

      it_behaves_like "machines that settle"

      it "does not send anybody to refresh, which runs no command", :aggregate_failures do
        turns
        expect([home, second].map { |root| use(root).then { dota("install") } }).to include(%r{skills/made\. Another machine has.*ran a source's command})
        expect(last_command_started.stderr).not_to include("already installed, and not what")
      end

      it "really differs, and lists one of them", :aggregate_failures do
        turns
        expect([home, second].map { installed("made", root: it) }).to eq([home, second])
        expect(File.readlines(manifest).grep(/made/).size).to eq(1)
      end
    end

    describe "with a file git ignores, on one of them" do
      before { File.write(File.join(profile, "src/skills/mine/.DS_Store"), "finder") }

      it_behaves_like "machines that settle"

      it "does not warn of a skill git ignores whole" do
        turn(home)
        File.write(File.join(profile, ".gitignore"), "src/skills/draft/\n", mode: "a")
        skill(File.join(profile, "src/skills"), "draft")
        dota("install")
        expect(dota("install")).not_to include("not in the file manifest")
      end

      it "does not list it, nor say that it differs", :aggregate_failures do
        turn(home)
        expect(File.read(manifest)).not_to include(".DS_Store")
        expect(dota("install")).not_to include("not what the file manifest lists")
      end
    end

    describe "with a file git ignores in a plugin and in its skill" do
      let(:extra) { "  - name: private-plugins\n    type: plugins\n    local: src/plugins\n" }

      before do
        skill(File.join(profile, "src/plugins/hut/skills"), "decode")
        %w[src/plugins/hut src/plugins/hut/skills/decode context].each { File.write(File.join(profile, it, ".DS_Store"), "finder") }
        HermeticGit.commit_all(profile)
        HermeticGit.git(profile, "push", "--quiet")
      end

      it_behaves_like "machines that settle"

      it "lists neither", :aggregate_failures do
        turn(home)
        expect(File.read(manifest)).to include(".agents/plugins/hut/skills/decode/SKILL.md", ".agents/skills/decode/SKILL.md")
        expect(File.read(manifest)).not_to include(".DS_Store")
      end
    end

    # The second has not heard of it, and still has the skill in its work directory.
    { "that cannot reach the source" => "-y", "that skips the sources" => "-y --no-sources" }.each do |what, flags|
      describe "with a skill its source dropped, and one #{what}" do
        before do
          publish("dropped")
          turns
          FileUtils.rm_rf(File.join(upstream, "skills/dropped"))
          HermeticGit.commit_all(upstream, "Drop it")
          use(home)
          ["local pull", "refresh", "local commit", "local push"].each { dota(it) }
          FileUtils.mv(upstream, "#{upstream}-gone")
        end

        it "never lists it again", :aggregate_failures do
          expect(listed).to eq(%w[mine tidy])
          expect(Array.new(3) { [turn(second, flags), turn(home)] }.flatten.uniq).to eq([HermeticGit.git(profile, "rev-parse", "HEAD")])
          expect(skills_in(second)).to eq(%w[dropped mine tidy])
          expect(HermeticGit.git(other, "show", "HEAD:config/file-manifest.csv")).not_to include("dropped")
        end

        it "says nothing of a skill it cannot list" do
          turn(second, flags)
          expect(last_command_started.stderr).not_to include("not in the file manifest")
        end
      end
    end

    describe "with a skill of the profile's own that changes, on a machine that skips the sources" do
      before do
        turns
        use(home)
        skill(File.join(profile, "src/skills"), "mine", "second")
        dota("install --no-sources -y")
      end

      it("lists what it is now") { expect(File.read(manifest)).to include(Digest::SHA256.file(File.join(profile, "src/skills/mine/SKILL.md")).hexdigest) }
    end

    # The second refreshed and shared it; the first cannot reach the source.
    { "that cannot reach the source" => "-y", "that skips the sources" => "-y --no-sources" }.each do |what, flags|
      describe "and one #{what}" do
        before do
          turns
          publish("tidy", "second")
          use(second)
          dota("refresh")
          dota("local commit")
          dota("local push")
          FileUtils.mv(upstream, "#{upstream}-gone")
        end

        it "leaves the newer rows alone", :aggregate_failures do
          expect { turn(home, flags) }.not_to(change { HermeticGit.git(remote, "rev-parse", "HEAD") })
          expect(last_command_started.stderr).to include("not what the file manifest lists: skills/tidy")
        end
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
      dota("refresh")
      %w[file-manifest source-commits].each { FileUtils.cp(File.join(second, ".config/dot-agent/profile/config/#{it}.csv"), File.join(profile, "config")) }
      use(home)
    end

    it("installs what the configuration says on the second") { expect([skills_in(second), installed("tidy", root: second)]).to eq([%w[mine tidy], "second"]) }

    it "names on the first what is not at the recorded commit, and leaves the manifest alone", :aggregate_failures do
      expect { dota("install") }.not_to(change { File.read(manifest) })
      expect(last_command_started.stderr).to include("installed, and not at the recorded commits: skills/tidy.")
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

  # Nothing in a row says which version it belongs to, so only the source can tell the two apart.
  describe "two versions of a skill, merged by git" do
    before do
      File.write(File.join(upstream, "skills/tidy/ref.md"), "first\n") && publish("tidy")
      dota("install")
      File.write(manifest, %w[SKILL.md ref.md].map { ".agents/skills/tidy/#{it},#{other[it]},up\n" }.join, mode: "a")
    end

    # The other version's digest sorts first for one file and last for the other.
    let(:other) { { "SKILL.md" => "0" * 64, "ref.md" => "f" * 64 } }

    # @return [Array<String>]
    def tidy_rows = File.readlines(manifest).grep(/tidy/).sort

    { "skips the sources" => "install --no-sources", "covers another part" => "install --agents-md" }.each do |what, command|
      it "are both kept by a run that #{what}" do
        expect { dota(command) }.not_to(change { tidy_rows })
      end
    end

    it "are both kept by a run that cannot reach the source" do
      HermeticGit.git(File.join(home, "work/.sources/up"), "remote", "set-url", "origin", "/nowhere")
      expect { dota("refresh") }.not_to(change { tidy_rows })
    end

    it "do not make a copy of one of them differ from the manifest" do
      expect(dota("install --no-sources")).not_to include("not what the file manifest lists")
    end

    it "become the one the source has, whole, once a run reads it", :aggregate_failures do
      dota("install --no-sources")
      dota("install")
      expect(tidy_rows.size).to eq(2)
      expect(tidy_rows.join).not_to match(/0{64}|f{64}/)
    end
  end

  describe "a skill that another source brings now" do
    let(:replacement) { expand_path("replacement") }

    before do
      dota("install")
      skill(File.join(replacement, "skills"), "tidy", "from another")
      HermeticGit.git(replacement, "init", "--quiet", "--initial-branch", "main")
      HermeticGit.commit_all(replacement)
      configure(configuration.sub("name: up", "name: another").sub(upstream, replacement))
    end

    it "is installed, and listed for that source", :aggregate_failures do
      expect(dota("install")).not_to include("not in the file manifest")
      expect(installed("tidy")).to eq("from another")
      expect(File.readlines(manifest).grep(/tidy/)).to match([/,another\n\z/])
    end

    it "is kept when it was edited, and said to differ", :aggregate_failures do
      skill(File.join(home, ".agents/skills"), "tidy", "mine now")
      expect(dota("install")).to include("skills/tidy differs from its source")
      expect(installed("tidy")).to eq("mine now")
      expect(File.readlines(manifest).grep(/tidy/)).to match([/,another\n\z/])
    end

    it "is installed too when the run before was stopped after it had fetched" do
      FileUtils.chmod(0o500, File.join(home, ".agents/skills"))
      dota("install")
      FileUtils.chmod(0o700, File.join(home, ".agents/skills"))
      dota("install")
      expect(installed("tidy")).to eq("from another")
    end

    it "is only relabelled when the source was renamed", :aggregate_failures do
      configure(configuration.sub("name: up", "name: renamed"))
      expect(dota("install")).not_to include("file manifest lists")
      expect(File.readlines(manifest).grep(/tidy/)).to match([/,renamed\n\z/])
    end
  end

  # The pull works, and leaves the source with nothing to install: its link in the work directory leads nowhere.
  describe "a source that printed a ✗" do
    before do
      dota("install")
      FileUtils.rm_rf(File.join(upstream, "skills/tidy"))
      File.write(File.join(upstream, "README.md"), "empty\n")
      HermeticGit.commit_all(upstream, "Drop everything")
    end

    %w[install refresh].each do |command|
      it "keeps its rows, and what it installed, on #{command}", :aggregate_failures do
        record_newest
        expect { dota(command) }.not_to(change { File.read(manifest) })
        expect(last_command_started).to have_exit_status(1)
        expect(last_command_started.stderr).to include("the #{command} is incomplete: sources: up")
        expect(installed("tidy")).to eq("first")
      end
    end

    it "keeps its rows when --overwrite replaces the whole folder" do
      FileUtils.rm_rf(File.join(home, ".agents/skills"))
      FileUtils.ln_s(upstream, File.join(home, ".agents/skills"))
      expect { dota("install --overwrite") }.not_to(change { File.read(manifest) })
    end
  end

  # Both stay in the configuration: a filter moves the skill from one to the other.
  describe "a skill that moves between two sources" do
    let(:replacement) { expand_path("replacement") }
    let(:both) { "#{configuration}  - name: another\n    type: skills\n    repo: #{replacement}\n" }

    before do
      skill(File.join(replacement, "skills"), "tidy", text)
      HermeticGit.git(replacement, "init", "--quiet", "--initial-branch", "main")
      HermeticGit.commit_all(replacement)
      configure(both.sub("repo: #{replacement}", "repo: #{replacement}\n    exclude_skills: /tidy/"))
      dota("install")
      configure(both.sub("repo: #{upstream}", "repo: #{upstream}\n    exclude_skills: /tidy/"))
    end

    # @return [Array<String>] the sources the manifest gives for it
    def sources_listed = File.readlines(manifest, chomp: true).grep(/tidy/).map { it.split(",").last }

    describe "with the same text" do
      let(:text) { "first" }

      it("names the new one") { expect { dota("install") }.to change { sources_listed }.from(%w[up]).to(%w[another]) }
    end

    describe "with another text" do
      let(:text) { "from another" }

      it "follows the new one", :aggregate_failures do
        dota("install")
        expect([installed("tidy"), sources_listed]).to eq(["from another", %w[another]])
      end

      it "names it when the copy was edited, and keeps that", :aggregate_failures do
        skill(File.join(home, ".agents/skills"), "tidy", "mine now")
        dota("install")
        expect([installed("tidy"), sources_listed]).to eq(["mine now", %w[another]])
      end

      it "follows it too after a run that was stopped once it had fetched" do
        FileUtils.chmod(0o500, File.join(home, ".agents/skills"))
        dota("install")
        FileUtils.chmod(0o700, File.join(home, ".agents/skills"))
        dota("install")
        expect([installed("tidy"), sources_listed]).to eq(["from another", %w[another]])
      end

      it "stays as it is while the old one cannot be read", :aggregate_failures do
        File.delete(File.join(home, "work/.sources/up/.git/HEAD"))
        dota("install")
        expect([installed("tidy"), sources_listed]).to eq(["first", %w[up]])
      end
    end
  end

  # A command has no recorded commit: what its next run brings waits for `refresh`.
  describe "what install says about updates" do
    let(:edition) { expand_path("edition") }
    let(:script) { "mkdir -p .agents/skills/made && cp #{edition} .agents/skills/made/SKILL.md" }
    let(:configuration) do
      "#{super()}#{YAML.dump([{ "name" => "made", "type" => "command", "install" => "sh -c #{script.shellescape}" }]).delete_prefix("---\n").gsub(/^/, "  ")}"
    end

    before do
      File.write(edition, "first\n")
      dota("install")
      File.write(edition, "second\n")
    end

    it("is nothing when there are none") { expect(dota("install")).not_to include("waiting") }

    it "is their number, and the command", :aggregate_failures do
      expect(dota("install --refetch").scan("1 installed skill or plugin has an update waiting: run `dota refresh`").size).to eq(1)
      expect(dota("refresh")).not_to include("waiting")
      expect(dota("install")).not_to include("waiting")
    end
  end

  describe "the first full install after one of AGENTS.md alone" do
    before { dota("install --agents-md") }

    it "warns of no skill, and lists them", :aggregate_failures do
      expect(dota("install")).not_to include("not in the file manifest")
      expect(listed).to eq(%w[mine tidy])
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
      receive("fresh")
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
      receive("tidy", "second")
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
      expect(last_command_started.stderr).to include("skills/tidy from up is not in the file manifest", "config/file-manifest.csv would be updated")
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
