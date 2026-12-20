# frozen_string_literal: true

require "fileutils"

# A throwaway home for `dota install` run in-process: one built skill
# and one plugin bundle in the work dir, and every directory the command
# writes to pointed inside the temp tree. CODEX_HOME and XDG_CONFIG_HOME are
# pinned as well, since a developer's own would send links out of it.
#
# `Kernel.system` is stubbed, so a run that reaches `gem install` installs
# nothing and the example can ask whether it was reached.
#
# Set `flags` for the command line, `existing` for files already in the
# home, and `existing_links` for symlinks there, made after the files so a
# link may point at one. The command runs in a `before` that sees all three.
RSpec.shared_context "with an install home" do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:agents) { File.join(home, ".agents") }
  let(:claude) { File.join(home, ".claude") }
  let(:work) { expand_path("work") }
  let(:flags) { "--no-sources" }
  # Files already in the home before the run, as path => content.
  let(:existing) { {} }
  # Symlinks already in the home before the run, as path => target.
  let(:existing_links) { {} }

  let(:profile_config) { "sources: []\n" }

  before do
    install_profile(home, profile_config) if profile_config
    allow(Kernel).to receive(:system).and_return(true)
    { File.join(work, "skills", "tidy", "SKILL.md") => "---\nname: tidy\n---\n",
      File.join(work, "plugins", "a-bundle", "plugin.json") => "{}\n" }
      .merge(existing.transform_keys { File.join(home, it) })
      .each do |path, body|
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, body)
      end
    existing_links.transform_keys { File.join(home, it) }.each do |path, target|
      FileUtils.mkdir_p(File.dirname(path))
      File.symlink(target, path)
    end
    { "HOME" => home, "AGENTS_DIR" => agents, "CLAUDE_DIR" => claude, "DOT_AGENT_ROOT" => work,
      "CODEX_HOME" => File.join(home, ".codex"), "XDG_CONFIG_HOME" => File.join(home, ".config") }
      .each { |name, value| set_environment_variable(name, value) }
    run_command_and_stop("dota install #{flags}", fail_on_error: false)
  end
end
