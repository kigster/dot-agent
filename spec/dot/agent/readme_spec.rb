# frozen_string_literal: true

require_relative "../../support/readme_guide"

# The README is the guide the product is built to. Its Usage table and its
# shell examples must name only commands that dispatch, and every command that
# dispatches must be in the table, in the order `dota --help` lists them.
RSpec.describe "the README's commands", type: :aruba do
  # @return [Array<String>] the names the help under `command` lists, or the subcommands it names
  def listed_by(command)
    run_command_and_stop(command)
    last_command_started.stdout.scan(/^  (\w[\w-]*)(?:, \w+)*\s{2,}\S/).flatten
  end

  # A group with a description of its own, such as `concept`, lists its
  # subcommands only in its own help.
  let(:groups) do
    listed_by("dota --help").select do |name|
      run_command_and_stop("dota #{name} --help")
      last_command_started.stdout.match?(/^(SUB)?COMMANDS$/)
    end
  end
  let(:registered) do
    listed_by("dota --help").flat_map { |name| groups.include?(name) ? listed_by("dota #{name} --help").map { |sub| "#{name} #{sub}" } : [name] }
  end
  let(:documented) { ReadmeGuide.usage_rows(groups:).map { it.join(" ") } }
  let(:in_shell_blocks) { ReadmeGuide.shell_commands(groups:).map { it.join(" ") } }

  it { expect(documented).not_to be_empty }
  it { expect(documented).to include("config validate", "install", "completion") }
  it { expect(documented).to eq(registered) }
  it { expect(in_shell_blocks).to include("install", "local clone", "local generate", "completion") }
  it { expect(registered).to include(*in_shell_blocks) }

  ReadmeGuide.usage_rows(groups: %w[concept local config]).map { it.join(" ") }.each do |words|
    describe "dota #{words}" do
      subject(:command) { last_command_started }

      before { run_command_and_stop("dota #{words} --help", fail_on_error: false) }

      it { is_expected.to have_exit_status(0) }
      it { is_expected.to have_output(/^  \S+ #{Regexp.escape(words)}\b/) }
    end
  end
end
