# frozen_string_literal: true

require "stringio"
require "tmpdir"
require "tty-prompt"

# Each flow at a terminal, held against what `dota agents` says about an empty
# block: it names the flows that do not ask which agents you use.
RSpec.describe Dot::Agent::Configure::Walk, "#call" do
  subject(:named) { message.include?(topics.title(flow).split(": ").first) }

  let(:message) { Dot::Agent::Sources.const_get(:ASKING).fetch("agents").last }
  let(:topics) { Dot::Agent::Configure::Topics.load(paths.topics) }
  let(:tmp) { Dir.mktmpdir }
  let(:paths) { Dot::Agent::Paths.default(env: {}, home: tmp) }
  let(:reporter) { Dot::Agent::Reporter.new(err: StringIO.new, color: false) }
  let(:asked) { [] }
  let(:prompt) { instance_double(TTY::Prompt) }
  let(:walk) { described_class.new(paths:, reporter:, prompt:, editor: ->(**) {}) }

  before do
    allow(prompt).to receive(:multi_select) do |question, menu, **|
      next menu.values unless question == "Which coding agents do you use?"

      asked << flow
      ["claude"]
    end
    walk.call(flow:, dry_run: true)
  end

  after { FileUtils.remove_entry(tmp) }

  Dot::Agent::Configure::Flows::NAMES.each do |name|
    describe "--flow #{name}" do
      let(:flow) { name }

      it("is named exactly when it does not ask") { is_expected.to be(asked.empty?) }
    end
  end
end
