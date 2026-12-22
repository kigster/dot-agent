# frozen_string_literal: true

require "io/console"
require "pty"
require "stringio"
require "timeout"

# The rest of the keys are in cli/questions_spec, through the real executable.
RSpec.describe Dot::Agent::TerminalPrompt do
  let(:terminal) { PTY.open }
  let(:keyboard) { terminal.first }
  let(:screen) { terminal.last }
  let(:output) { StringIO.new }
  let(:prompt) { described_class.new(input: screen, output:) }

  after { terminal.each { it.close unless it.closed? } }

  describe "with a person at the terminal" do
    let!(:person) do
      Thread.new do
        sleep 0.02 until output.string.include?("Push?")
        sleep 0.1
        keyboard.write("n\r")
      end
    end

    before { keyboard.write("y\r") }

    after { person.join }

    it("reads the answer, not what was typed before the question") { expect(Timeout.timeout(5) { prompt.yes?("Push?") }).to be(false) }
  end

  { "a menu" => ->(prompt) { prompt.select("Which?", %w[a b]) }, "a multiple choice" => ->(prompt) { prompt.multi_select("Which?", %w[a b]) },
    "a yes-or-no question" => ->(prompt) { prompt.yes?("Push?") } }.each do |what, ask|
    describe "when the terminal hangs up at #{what}" do
      before do
        screen
        keyboard.close
      end

      it { expect { Timeout.timeout(5) { ask.call(prompt) } }.to raise_error(EOFError) }
    end
  end
end
