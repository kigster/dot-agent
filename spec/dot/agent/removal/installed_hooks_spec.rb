# frozen_string_literal: true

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

    it "is named, with what becomes of its script" do
      removal
      expect(err.string).to include("#{script} kept: changed since dota added it; it runs a script of the profile, which is removed")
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
