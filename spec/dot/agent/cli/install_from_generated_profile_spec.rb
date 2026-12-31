# frozen_string_literal: true

require "fileutils"
require "yaml"

# The profile's own skills reach the machine the way every other source's do:
# copied as real files into ~/.agents/skills, then linked into ~/.claude.
# The profile is made by the generator and configured the way
# `dota configure --answers` configures it, and the installer reads it back
# through its marker.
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
  let(:answers_file) { expand_path("answers.yml").tap { File.write(it, "flow: minimal\nsources:\n  private-skills: keep\n") } }
  let(:paths) { Dot::Agent::Paths.default(env: environment, home:) }
  let(:quiet) { Dot::Agent::Reporter.new(err: StringIO.new, color: false) }

  before do
    FileUtils.mkdir_p(home)
    environment.each { |name, value| set_environment_variable(name, value) }
    Dot::Agent::Generator.new(paths:, reporter: quiet).call
    Dot::Agent::Configure.write(paths:, reporter: quiet, prompt: nil, answers: answers_file)
    FileUtils.mkdir_p(File.join(profile, "src", "skills", "notes"))
    File.write(File.join(profile, "src", "skills", "notes", "SKILL.md"), "---\nname: notes\n---\n")
    run_command_and_stop("dota install --no-agents-md", fail_on_error: false)
  end

  it "installs none of the gem's skills but those about dota", :aggregate_failures do
    expect(command).to have_exit_status(0)
    expect(File).to exist(File.join(profile, ".dot-agent.yml"))
    expect(File.read(agents_skill)).to eq("---\nname: notes\n---\n")
    expect(File.symlink?(agents_skill) || File.symlink?(File.dirname(agents_skill))).to be(false)
    expect(File.realpath(File.join(home, ".claude", "skills", "notes", "SKILL.md"))).to eq(File.realpath(agents_skill))
    expect(Dir.children(File.join(agents, "skills"))).to contain_exactly("notes", *Dot::Agent::OwnSkills::NAMES)
  end

  # The warning keeps a configuration tried on one machine from being mistaken
  # for the one every machine pulls, so it needs a profile with a history.
  describe "when the profile is committed" do
    # The warning is drawn in a box that wraps it, so only its first words are matched.
    let(:warning) { /configuration\.yml has uncommitted/ }

    before { HermeticGit.commit_all(profile, "Start the profile") }

    describe "and its configuration is unchanged" do
      before { run_command_and_stop("dota install --no-agents-md", fail_on_error: false) }

      it "exits 0", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(command).not_to have_output(warning)
      end
    end

    describe "and its configuration is edited" do
      before do
        File.write(File.join(profile, "config", "configuration.yml"), "# edited on this machine\n", mode: "a")
        run_command_and_stop("dota install --no-agents-md", fail_on_error: false)
      end

      it "exits 0, warns", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(command).to have_output(warning)
      end
    end
  end
end
