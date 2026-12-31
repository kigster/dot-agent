# frozen_string_literal: true

require "fileutils"

# A home directory reached through a symlink, run through all three steps:
# nothing may leave ~/.agents because a second run spells a path differently.
RSpec.describe "dota install with a linked home", type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("linked") }
  let(:configuration) { "sources:\n  - name: bundled\n    type: skills\n    bundled: true\n    include_skills: /-conventions\\z/\n" }
  let(:skills) { (Dir.children(File.join(home, ".agents", "skills")) - Dot::Agent::OwnSkills::NAMES).sort }

  before do
    FileUtils.mkdir_p(expand_path("real"))
    File.symlink(expand_path("real"), home)
    install_profile(home, configuration)
    { "HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config") }.each { |name, value| set_environment_variable(name, value) }
    %w[DOT_AGENT_ROOT AGENTS_DIR CLAUDE_DIR CODEX_HOME].each { delete_environment_variable(it) }
    2.times { run_command_and_stop("dota install", fail_on_error: false) }
  end

  it { is_expected.to have_exit_status(0) }
  it { expect(skills).to eq(%w[markdown-conventions python-conventions ruby-conventions ruby-rspec-conventions]) }
  it { is_expected.not_to have_output(/no longer|removed/) }
end
