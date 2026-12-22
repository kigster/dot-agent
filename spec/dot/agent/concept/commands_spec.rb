# frozen_string_literal: true

# The flowcharts and the document name commands, and nothing else would notice
# one that was renamed: every `dota ...` they show must dispatch.
RSpec.describe "the commands `dota concept` names" do # rubocop:disable RSpec/DescribeClass
  # Drawn before they exist. Take each off the list as its pull request adds it;
  # the last example fails until you do.
  let(:pending_commands) { ["local remove", "local gather", "local purge", "hooks"] }

  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/home/alan") }
  let(:drawn) do
    Dir.glob(File.join(paths.concept_diagrams, "*.mmd")).flat_map { File.read(it).scan(/\[ dota ([^\]]+) \]/).flatten }
  end
  let(:written) { File.read(paths.explanation).scan(/(?:`|^)dota ([^`\n]+)/).flatten }

  # @param phrase [String] what follows `dota`
  # @return [String, nil] why it would not run, nil when it would
  def fault(phrase)
    words = phrase.split.take_while { it.match?(/\A[a-z]/) }
    result = Dot::Agent::CLI.get(words)
    return "#{phrase}: no such command" unless result.found? && !(result.command <= Dot::Agent::CLI::Group && words.size > 1)

    flags = phrase.scan(/--([a-z-]+)/).flatten - result.command.options.map { it.name.to_s.tr("_", "-") }
    "#{phrase}: no such flag" if flags.any?
  end

  it { expect(drawn).to include("configure --edit", "install") }
  it { expect(written).to include("install", "refresh") }
  it { expect(drawn.uniq.reject { |phrase| pending_commands.any? { phrase.start_with?(it) } }.filter_map { fault(it) }).to be_empty }
  it { expect(written.uniq.reject { |phrase| pending_commands.any? { phrase.start_with?(it) } }.filter_map { fault(it) }).to be_empty }

  it("waits for no command that exists") { expect(pending_commands.select { fault(it).nil? }).to be_empty }
end
