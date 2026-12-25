# frozen_string_literal: true

require "fileutils"
require_relative "../../checkout/profile_repository"

# `dota local remove` after a real `dota install`, with the profile pushed to a
# bare repository on disk. What it keeps and refuses is in removal_spec.rb.
RSpec.describe "dota local remove", type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:profile) { File.join(home, ".config/dot-agent/profile") }
  let(:remote) { expand_path("profile.git") }

  before do
    ProfileRepository::ENVIRONMENT
      .merge("HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config"), "CODEX_HOME" => File.join(home, ".codex"),
             "DOT_AGENT_ROOT" => File.join(home, ".local/share/dot-agent"), "AGENTS_DIR" => File.join(home, ".agents"),
             "CLAUDE_DIR" => File.join(home, ".claude"))
      .each { |name, value| set_environment_variable(name, value) }
    install_profile(home, "sources:\n  - name: mine\n    type: skills\n    local: src/skills\n")
    write(File.join(profile, ".gitignore"), "config/configuration.schema.json\n")
    write(File.join(profile, "src/skills/tidy/SKILL.md"), "---\nname: tidy\n---\n")
    write(File.join(home, ".claude/settings.json"), "{}\n")
    HermeticGit.git(profile, "init", "--quiet", "--initial-branch", "main")
    HermeticGit.git(home, "init", "--quiet", "--bare", "--initial-branch", "main", remote)
    HermeticGit.git(profile, "remote", "add", "origin", remote)
    dota("install")
    HermeticGit.commit_all(profile)
    HermeticGit.git(profile, "push", "--quiet", "-u", "origin", "HEAD")
  end

  # @param path [String]
  # @param body [String]
  # @return [void]
  def write(path, body)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end

  # @param words [String]
  # @return [void]
  def dota(words) = run_command_and_stop("dota #{words}", fail_on_error: false)

  # @return [Array<String>] every file and link in the home but the work directory's
  def tree
    Dir.glob("**/*", File::FNM_DOTMATCH, base: home)
       .reject { it.start_with?(".local/") || (File.directory?(File.join(home, it)) && !File.symlink?(File.join(home, it))) }.sort
  end

  it("starts from an installed home") { expect(tree).to include(".agents/skills/tidy/SKILL.md", ".claude/CLAUDE.md", ".claude/skills") }

  %w[remove r].each do |name|
    describe "as #{name} --yes" do
      before { dota("local #{name} --yes") }

      it "leaves the remote, says it on STDERR only", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(tree).to eq(%w[.claude/settings.json])
        expect(File).not_to exist(profile)
        expect(HermeticGit.git(remote, "log", "--format=%s", "main")).to eq("seed\n")
        expect([command.stdout, command.stderr]).to match(["", include("~/.agents/skills/tidy", "removed the profile")])
      end
    end
  end

  describe "with --dry-run" do
    it "lists it and removes nothing", :aggregate_failures do
      expect { dota("local remove -n") }.not_to(change { tree })
      expect(command).to have_exit_status(0)
      expect(command.stderr).to include("~/.agents/skills/tidy", "dry run: nothing was removed")
    end
  end

  describe "with nobody at a terminal and no -y" do
    it "is a usage error", :aggregate_failures do
      expect { dota("local remove") }.not_to(change { tree })
      expect(command).to have_exit_status(64)
    end
  end

  describe "with a change that is not committed" do
    before { write(File.join(profile, "context/new.md"), "new\n") }

    it "refuses, and names the commands", :aggregate_failures do
      expect { dota("local remove -y") }.not_to(change { tree })
      expect(command).to have_exit_status(78)
      expect(command.stderr).to include("context/new.md", "dota local commit", "dota local push")
    end
  end

  describe "with a commit that is not pushed" do
    before do
      write(File.join(profile, "context/new.md"), "new\n")
      HermeticGit.commit_all(profile, "More")
      dota("local remove -y")
    end

    it { is_expected.to have_exit_status(78) }
    it { expect(command.stderr).to include("dota local push") }
  end

  # What LC_ALL=C makes of the default encoding. The launcher sets it right.
  describe "in a locale without accents, with names that have some" do
    around do |example|
      saved = Encoding.default_external
      silently { Encoding.default_external = Encoding::US_ASCII }
      example.run
    ensure
      silently { Encoding.default_external = saved }
    end

    before do
      write(File.join(profile, "context/caf\u00e9.md"), "coffee\n")
      write(File.join(profile, "src/skills/tidy/\u00e9t\u00e9.md"), "summer\n")
      dota("install")
      HermeticGit.commit_all(profile)
      HermeticGit.git(profile, "push", "--quiet")
      write(File.join(home, ".agents/skills/tidy/\u00e0-moi.md"), "mine\n")
      dota("local remove -y")
    end

    # @return [void]
    def silently
      verbose = $VERBOSE
      $VERBOSE = nil
      yield
    ensure
      $VERBOSE = verbose
    end

    it "removes what dota installed, and keeps the rest", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(tree.map { it.dup.force_encoding(Encoding::UTF_8) }).to eq(%W[.agents/skills/tidy/\u00e0-moi.md .claude/settings.json])
    end
  end

  describe "with no profile" do
    before do
      FileUtils.rm_rf(profile)
      dota("local remove -y")
    end

    it { is_expected.to have_exit_status(78) }
  end

  describe "with --profile naming a directory that is not one" do
    before do
      write(expand_path("precious/notes.md"), "mine\n")
      dota("local remove -y --profile #{expand_path("precious")}")
    end

    it { is_expected.to have_exit_status(78) }
    it { expect(File).to exist(expand_path("precious/notes.md")) }
  end
end
