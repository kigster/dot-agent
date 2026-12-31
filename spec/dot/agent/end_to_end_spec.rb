# frozen_string_literal: true

require "digest"
require "etc"
require "open3"
require_relative "../../support/editor_scripts"
require_relative "../../support/readme_guide"
require_relative "checkout/profile_repository"

# The README's two walks, run for real: real git, a stand-in editor, and a
# home, a profile directory and a working directory made for the example. No
# network: the profile's remote is a bare repository on disk, and the only
# sources are the gem's own skills and the profile's.
RSpec.describe "the README's walk-throughs", type: :aruba do
  include EditorScripts

  let(:scratch) { expand_path("scratch") }
  let(:home) { File.join(scratch, "home") }
  let(:scripts_dir) { File.join(scratch, "editors") }
  let(:profile) { File.join(home, ".config", "dot-agent", "profile") }
  let(:agents) { File.join(home, ".agents") }
  let(:claude) { File.join(home, ".claude") }
  let(:configuration) do
    <<~YAML
      agents: []
      executables:
        - name: shell
          exists: command -v sh
          installer: exit 1
      sources:
        - name: bundled
          type: skills
          bundled: true
          include_skills: /\\Amarkdown-conventions\\z/
        - name: private-skills
          type: skills
          local: src/skills
    YAML
  end
  let(:outcomes) { {} }
  let(:snapshots) { {} }
  let(:real_home) { Etc.getpwuid.dir }
  let!(:real_home_before) { real_home_places }

  before do
    FileUtils.mkdir_p([home, scripts_dir])
    ProfileRepository::ENVIRONMENT
      .merge("HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config"), "CODEX_HOME" => File.join(home, ".codex"),
             "DOT_AGENT_ROOT" => File.join(home, ".local", "share", "dot-agent"), "AGENTS_DIR" => agents,
             "CLAUDE_DIR" => claude, "PATH" => "#{scripts_dir}#{File::PATH_SEPARATOR}#{ENV.fetch("PATH")}")
      .each { |name, value| set_environment_variable(name, value) }
    install_editor("code", replacement: "#{configuration}\n# reviewed on this machine\n")
  end

  # @return [Hash{String => String}] every file and link under root, git's own files left out
  def tree_of(root)
    paths = Dir.glob("**/*", File::FNM_DOTMATCH, base: root).grep_v(%r{(\A|/)(\.git(/|\z)|\.\.?\z)})
    paths.sort.to_h { [it, entry_of(File.join(root, it))] }
  end

  # @return [String] a link's target, "dir", or a file's digest
  def entry_of(path)
    return "-> #{File.readlink(path)}" if File.symlink?(path)

    File.directory?(path) ? "dir" : Digest::SHA256.file(path).hexdigest
  end

  # @param written [String] a link as the README writes it, like `$CODEX_HOME/AGENTS.md`
  # @return [String] where that is in the scratch home
  def link_path(written)
    written.sub("~", home).sub("$CODEX_HOME", File.join(home, ".codex")).sub("$XDG_CONFIG_HOME", File.join(home, ".config"))
  end

  # @return [Array] whether the link exists, whether it is relative, and where it resolves
  def link_facts(link) = [File.symlink?(link), !File.readlink(link).start_with?("/"), File.realpath(link)]

  # @return [Array, nil] what a stat of the path shows, without following a link
  def lstat_of(path)
    return unless File.exist?(path) || File.symlink?(path)

    stat = File.lstat(path)
    [stat.mtime, stat.ftype, (File.readlink(path) if stat.symlink?), (Dir.children(path).sort if stat.directory?)]
  end

  # What a real home would show if a command had written there: the places
  # `install` touches. A method, because it has to look again each time.
  #
  # @return [Hash{String => Array, nil}]
  def real_home_places
    %w[.agents .config/dot-agent .local/share/dot-agent AGENTS.md .claude/CLAUDE.md .codex/AGENTS.md .config/AGENTS.md]
      .to_h { |place| [place, lstat_of(File.join(real_home, place))] }
  end

  # Runs one `dota` command and keeps what it did under `name`.
  #
  # @return [void]
  def dota(name, arguments)
    run_command_and_stop("dota #{arguments}", fail_on_error: false)
    outcomes[name] = last_command_started
  end

  # A profile made by `dota local generate`, published to a bare repository on
  # disk, then given the configuration above and one skill of its own,
  # committed and pushed: the repository the owner would have on GitHub.
  #
  # @return [String] the bare repository's path
  def publish_profile
    seed = File.join(scratch, "seed")
    bare = File.join(scratch, "my-agent-profile.git")
    ProfileRepository.git(scratch, "init", "--quiet", "--bare", bare)
    run_command_and_stop("dota local generate -y #{bare} #{seed}")
    File.write(File.join(seed, "config", "configuration.yml"), configuration)
    FileUtils.mkdir_p(File.join(seed, "src", "skills", "my-skill"))
    File.write(File.join(seed, "src", "skills", "my-skill", "SKILL.md"), "---\nname: my-skill\ndescription: mine\n---\nHello\n")
    HermeticGit.commit_all(seed, "Configure my profile")
    HermeticGit.git(seed, "push", "--quiet", "origin", "HEAD")
    bare
  end

  describe "setting up another machine" do
    before do
      dota(:clone, "local clone #{publish_profile}")
      dota(:configure, "configure --edit --with vscode")
      snapshots[:before_dry_run] = tree_of(home)
      dota(:dry_run, "install --dry-run")
      snapshots[:after_dry_run] = tree_of(home)
      dota(:install, "install --no-executables")
      snapshots[:after_install] = tree_of(home)
      dota(:again, "install")
      dota(:list, "list")
      dota(:refresh, "refresh")
      dota(:validate, "config validate")
    end

    it "clones a private profile, and keeps the schema copy out of git", :aggregate_failures do # rubocop:disable RSpec/ExampleLength
      expect(outcomes.values.map(&:exit_status)).to all(eq(0))
      expect(real_home_places).to eq(real_home_before)
      expect(snapshots[:after_dry_run]).to eq(snapshots[:before_dry_run])
      expect(tree_of(home)).to eq(snapshots[:after_install])
      expect(outcomes[:list].stdout).to include("bundled").and include("private-skills")
      expect([File.stat(profile).mode & 0o777, File.read(File.join(profile, ".gitignore"))])
        .to match([0o700, include("config/configuration.schema.json")])
      # edits the configuration through the editor, then validates it
      expect(arguments_of("code")).to eq(["--wait", File.join(profile, "config", "configuration.yml")])
      expect(File.read(File.join(profile, "config", "configuration.yml"))).to end_with("# reviewed on this machine\n")
      expect(outcomes[:configure].stderr).to include("#{profile}/config/configuration.yml is valid")
      # says what a dry run would do, and writes nothing
      expect(outcomes[:dry_run].stderr + outcomes[:dry_run].stdout).to include("dry run")
      expect(snapshots[:before_dry_run]).not_to include(".agents/AGENTS.md")
      expect(snapshots[:after_install]).to include(".agents/AGENTS.md")
      # puts the gem's generic text, then the profile's, in ~/.agents/AGENTS.md
      generic = File.read(File.expand_path("../../../resources/config/AGENTS.md", __dir__)).chomp
      mine = File.read(File.join(profile, "config", "AGENTS.md")).chomp
      expect(File.read(File.join(agents, "AGENTS.md"))).to match(/#{Regexp.escape(generic)}.*#{Regexp.escape(mine)}/m)
      # installs the chosen skills, the profile's context and the helper scripts, the skills about dota, and no more
      expect(Dir.children(File.join(agents, "skills"))).to contain_exactly("markdown-conventions", "my-skill", *Dot::Agent::OwnSkills::NAMES)
      expect(Dir.children(File.join(agents, "context")).sort).to eq(Dir.children(File.join(profile, "context")).sort)
      expect(Dir.children(File.join(agents, "bin")).sort).to eq(%w[create-branch-name create-worktree pr-review-labels setup-worktree])
      # links every agent's instructions file, as the README's Instructions table says
      facts = ReadmeGuide.instruction_links.to_h { [it, link_facts(link_path(it))] }
      expect(facts.values.uniq).to eq([[true, true, File.realpath(File.join(agents, "AGENTS.md"))]])
      expect(ReadmeGuide.instruction_links.size).to be >= 6
      # links each folder of ~/.agents into ~/.claude
      expect(%w[bin context plugins skills].map { File.realpath(File.join(claude, it)) })
        .to eq(%w[bin context plugins skills].map { File.realpath(File.join(agents, it)) })
    end
  end

  describe "setting up the first machine" do
    let(:bare) { File.join(scratch, "my-agent-profile.git") }

    before do
      ProfileRepository.git(scratch, "init", "--quiet", "--bare", bare)
      dota(:generate, "local generate -y #{bare}")
      dota(:configure, "configure --flow minimal")
      dota(:edit, "configure --edit --with vscode")
      dota(:install, "install")
    end

    it "offers the commands that keep the profile", :aggregate_failures do
      expect(outcomes.values.map(&:exit_status)).to all(eq(0))
      expect(outcomes[:generate].stderr).to include("next: `dota configure`")
      expect(File).to exist(File.join(profile, ".dota.customizations.yml"))
      expect(outcomes[:install].stderr).to include("to keep it, run:", "push -u origin HEAD")
      expect(File.read(File.join(profile, "config", "AGENTS.md"))).to start_with("# Personal instructions")
      expect(File.directory?(File.join(profile, ".git"))).to be(true)
      expect(File.read(File.join(agents, "AGENTS.md"))).to include("Personal instructions")
      expect(File.realpath(File.join(home, "AGENTS.md"))).to eq(File.realpath(File.join(agents, "AGENTS.md")))
      expect(real_home_places).to eq(real_home_before)
    end
  end
end
