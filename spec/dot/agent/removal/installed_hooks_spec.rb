# frozen_string_literal: true

require "English"
require "stringio"
require "tty-prompt"
require_relative "../checkout/profile_repository"

# `dota local remove` in a home whose agents run hooks that dota added, beside
# one the person wrote.
RSpec.describe Dot::Agent::Removal::InstalledHooks do
  subject(:removal) { Dot::Agent::Removal.new(paths:, reporter:, prompt:).call(yes:, dry_run:) }

  include_context "with a hermetic git"
  include_context "with a hooks profile"

  let(:agents) { %w[claude pi] }
  let(:scripts) { { "guard.sh" => "#!/bin/sh\n" } }
  let(:script) { File.join(paths.profile, "src/hooks/guard.sh") }
  let(:guard) { { "type" => "command", "script" => "src/hooks/guard.sh" } }
  let(:theirs) { { "hooks" => { "PreToolUse" => [{ "matcher" => "Write", "hooks" => [{ "type" => "command", "command" => "my-own-guard" }] }] } } }
  let(:instructions) { File.join(paths.agents, "AGENTS.md") }
  let(:prompt) { nil }
  let(:yes) { true }
  let(:dry_run) { false }

  before do
    write(File.join(paths.profile, ".dot-agent.yml"), "schema_version: 1\ntype: personal-profile\n")
    write(File.join(paths.skills, "tidy/SKILL.md"), "tidy\n")
    HermeticGit.git(paths.profile, "init", "--quiet", "--initial-branch", "main")
    HermeticGit.git(root, "init", "--quiet", "--bare", File.join(root, "profile.git"))
    HermeticGit.git(paths.profile, "remote", "add", "origin", File.join(root, "profile.git"))
    Dot::Agent::Copier.new(paths:, reporter: Dot::Agent::Reporter.new(err: StringIO.new, color: false)).call
    HermeticGit.commit_all(paths.profile)
    HermeticGit.git(paths.profile, "push", "--quiet", "-u", "origin", "HEAD")
    write(settings, JSON.generate(theirs))
    install(typescript: true)
    err.truncate(0)
  end

  # @return [Exception, nil]
  def attempt
    removal
    nil
  rescue Dot::Agent::Error => e
    e
  end

  # @return [Array<Boolean>] whether the profile, an installed file and the generated plugin are there
  def there = [paths.profile, instructions, pi_file].map { File.exist?(it) }

  it "takes out what dota added, and keeps the person's own hook", :aggregate_failures do
    removal
    expect(json(settings)).to eq(theirs)
    expect(there).to eq([false, false, false])
  end

  it "lists them before anything goes" do
    removal
    expect(err.string).to match(%r{To be removed.*~/\.claude/settings\.json: PreToolUse.*#{script} \(a hook\).*dota-hooks\.ts \(a hook\).*removed the profile}m)
  end

  describe "a hook somebody edited" do
    before { write(settings, File.read(settings).sub("guard.sh\"", "guard.sh\", \"timeout\": 9")) }

    it("stays") { expect { removal }.not_to(change { File.read(settings) }) }

    it "is named once, with what to do about it", :aggregate_failures do
      removal
      expect(err.string).to include("~/.claude/settings.json: PreToolUse(Bash) #{script} kept, but it runs something in the profile, which goes: " \
                                    "delete this hook from that file")
      expect(err.string).not_to include("changed since dota added it")
    end
  end

  describe "what stays and runs something in the profile" do
    # @param command [String] what the hook becomes, in Claude Code's settings and in Pi's plugin
    # @return [void]
    def change_command(command)
      data = json(settings)
      data["hooks"]["PreToolUse"].last["hooks"].first["command"] = command
      write(settings, JSON.generate(data))
      write(pi_file, File.read(pi_file).sub(JSON.generate(script)) { JSON.generate(command) })
    end

    it "is named in an edited plugin, by its line", :aggregate_failures do
      write(pi_file, "// mine\n#{File.read(pi_file)}")
      number = File.readlines(pi_file).index { it.include?(script) } + 1
      removal
      expect(err.string).to include(%(~/.pi/agent/extensions/dota-hooks.ts: line #{number}: "command": "#{script}"), "delete this hook from that file")
      expect(File).to exist(pi_file)
    end

    it "is not named in a plugin that goes" do
      removal
      expect(err.string).not_to include("kept")
    end

    ["env DEBUG=1 PROFILE/x", "sh -c 'exec \"PROFILE/x\"'", "ruby -IPROFILE/lib x", "set -e\nPROFILE/x", "set -e\n~/.config/dot-agent/profile/x",
     "env\tPROFILE/x", "~/.config//dot-agent/profile/x", "cd $HOME/.config/dot-agent/profile && ./x", "${HOME}/.config/dot-agent/profile/x",
     "$XDG_CONFIG_HOME/dot-agent/profile/x", "\"${XDG_CONFIG_HOME}\"/dot-agent/profile/x",
     "${XDG_CONFIG_HOME:-${HOME}/.config}/dot-agent/profile/x"].each do |form|
      it "is named in a settings file and in a plugin when its command is #{form.inspect}", :aggregate_failures do
        command = form.sub("PROFILE", paths.profile)
        change_command(command)
        removal
        expect(err.string).to match(/settings\.json: PreToolUse\(Bash\) #{Regexp.escape(command.lines.first.chomp)} kept, but it runs something/)
        expect(err.string).to match(/dota-hooks\.ts: line \d+: "command": #{Regexp.escape(JSON.generate(command))}.* kept, but it runs something/)
      end
    end

    it "is not a hook that runs something beside the profile" do
      change_command("#{paths.profile}-backup/guard.sh")
      removal
      expect(err.string).not_to include("in the profile, which goes")
    end

    it "is named in a file dota has no record of, even one it could not merge into" do
      write(codex_file, "{ // mine\n  \"command\": \"#{script}\"\n}")
      removal
      expect(err.string).to include("~/.codex/hooks.json: line 2: \"command\": \"#{script}\" kept, but")
    end

    it "is named when the profile is a link, which its path goes through", :aggregate_failures do
      File.symlink(File.join(home, "checkout").tap { File.rename(paths.profile, it) }, paths.profile)
      change_command("env DEBUG=1 #{script}")
      removal
      expect(err.string).to include("env DEBUG=1 #{script} kept, but")
      expect(File).to exist(File.join(home, "checkout/src/hooks/guard.sh"))
    end
  end

  describe "a home whose path has a space" do
    let(:home) { File.join(File.realpath(Dir.mktmpdir("hooks-")), "Alan Turing").tap { FileUtils.mkdir_p(it) } }

    after { FileUtils.rm_rf(File.dirname(home)) }

    it "names an edited hook and an edited plugin all the same", :aggregate_failures do
      [settings, pi_file].each { |file| write(file, File.read(file).sub('guard.sh"', 'guard.sh", "timeout": 9')) }
      removal
      expect(err.string).to match(/settings\.json: PreToolUse\(Bash\) \S+Alan\\ Turing\S+ kept, but it runs something in the profile/)
      expect(err.string).to match(/dota-hooks\.ts: line \d+: .*Alan\\\\ Turing.* kept, but it runs something in the profile/)
    end
  end

  describe "a run killed between the hooks and the files" do
    let(:killed) do
      fork do
        allow(Dot::Agent::Removal::Eraser).to receive(:new) { exit!(9) }
        removal
        exit!(1)
      end
    end

    before { Process.wait(killed) }

    it "has taken the hooks out and nothing else", :aggregate_failures do
      expect($CHILD_STATUS.exitstatus).to eq(9)
      expect(json(settings)).to eq(theirs)
      expect(File).to exist(instructions)
    end

    it "is finished by the next one", :aggregate_failures do
      removal
      expect(json(settings)).to eq(theirs)
      expect(there).to eq([false, false, false])
    end
  end

  it "refuses before anything goes when a settings file cannot be read", :aggregate_failures do
    write(settings, "{ // mine\n}")
    expect(attempt).to be_a(Dot::Agent::ConfigError)
    expect(there).to all(be(true))
  end

  describe "a dry run" do
    let(:dry_run) { true }

    it "lists them and changes nothing", :aggregate_failures do
      expect { removal }.not_to(change { [File.read(settings), there] })
      expect(err.string).to include("(a hook)")
    end
  end

  describe "hooks that change while the question waits" do
    let(:yes) { false }
    let(:prompt) { instance_double(TTY::Prompt) }

    before { allow(prompt).to receive(:yes?) { write(settings, JSON.generate(theirs)) || true } }

    it "stop it before anything goes", :aggregate_failures do
      expect(attempt).to have_attributes(message: /the hooks changed since the list was shown/)
      expect(there).to all(be(true))
    end
  end

  describe "a settings file that cannot be replaced" do
    before { File.chmod(0o500, File.dirname(settings)) }

    after { File.chmod(0o700, File.dirname(settings)) }

    it "leaves the profile and the installed files", :aggregate_failures do
      skip "root writes anywhere" if Process.uid.zero?
      expect(attempt).to have_attributes(message: /could not take the hooks out.*The profile is still there/)
      expect(there.first(2)).to all(be(true))
    end
  end
end
