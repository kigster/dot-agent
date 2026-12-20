# frozen_string_literal: true

require "fileutils"
require "open3"
require "yaml"

# The profile's own skills reach the machine the way every other source's do:
# copied as real files into ~/.agents/skills, then linked into ~/.claude.
# The profile is made by the generator, the way `dota generate --answers`
# makes it, and the installer reads it back through its marker.
RSpec.describe Dot::Agent::CLI::Install, type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:agents) { File.join(home, ".agents") }
  let(:profile) { File.join(home, ".config", "dot-agent", "profile") }
  let(:agents_skill) { File.join(agents, "skills", "notes", "SKILL.md") }
  let(:environment) do
    { "HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config"), "DOT_AGENT_ROOT" => expand_path("work"),
      "AGENTS_DIR" => agents, "CLAUDE_DIR" => File.join(home, ".claude"), "CODEX_HOME" => File.join(home, ".codex") }
  end
  let(:answers_file) { expand_path("answers.yml").tap { File.write(it, "flow: minimal\nprivate-skills: true\n") } }

  before do
    FileUtils.mkdir_p(home)
    environment.each { |name, value| set_environment_variable(name, value) }
    Dot::Agent::Generator.new(paths: Dot::Agent::Paths.default(env: environment, home:), reporter: Dot::Agent::Reporter.new(err: StringIO.new, color: false),
                              prompt: nil).call(flow: nil, answers: answers_file)
    FileUtils.mkdir_p(File.join(profile, "src", "skills", "notes"))
    File.write(File.join(profile, "src", "skills", "notes", "SKILL.md"), "---\nname: notes\n---\n")
    run_command_and_stop("dota install --no-agents-md", fail_on_error: false)
  end

  it { is_expected.to have_exit_status(0) }
  it { expect(File).to exist(File.join(profile, ".dot-agent.yml")) }
  it { expect(File.read(agents_skill)).to eq("---\nname: notes\n---\n") }
  it { expect(File.symlink?(agents_skill) || File.symlink?(File.dirname(agents_skill))).to be(false) }
  it { expect(File.realpath(File.join(home, ".claude", "skills", "notes", "SKILL.md"))).to eq(File.realpath(agents_skill)) }
  it("installs none of the gem's skills") { expect(Dir.children(File.join(agents, "skills"))).to eq(%w[notes]) }

  # The warning keeps a configuration tried on one machine from being mistaken
  # for the one every machine pulls, so it needs a profile with a history.
  describe "when the profile is committed" do
    let(:git_identity) do
      { "GIT_AUTHOR_NAME" => "Alan Turing", "GIT_AUTHOR_EMAIL" => "alan.turing@manchester.edu",
        "GIT_COMMITTER_NAME" => "Alan Turing", "GIT_COMMITTER_EMAIL" => "alan.turing@manchester.edu" }
    end
    # The warning is drawn in a box that wraps it, so only its first words are matched.
    let(:warning) { /configuration\.yml has uncommitted/ }

    before do
      Open3.capture2e(git_identity, "git", "-C", profile, "add", "--all")
      Open3.capture2e(git_identity, "git", "-C", profile, "commit", "--quiet", "-m", "Start the profile")
    end

    describe "and its configuration is unchanged" do
      before { run_command_and_stop("dota install --no-agents-md", fail_on_error: false) }

      it { is_expected.to have_exit_status(0) }
      it { is_expected.not_to have_output(warning) }
    end

    describe "and its configuration is edited" do
      before do
        File.write(File.join(profile, "config", "configuration.yml"), "# edited on this machine\n", mode: "a")
        run_command_and_stop("dota install --no-agents-md", fail_on_error: false)
      end

      it { is_expected.to have_exit_status(0) }
      it { is_expected.to have_output(warning) }
    end
  end
end
