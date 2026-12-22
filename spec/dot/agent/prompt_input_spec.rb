# frozen_string_literal: true

require "io/console"
require "pty"
require "stringio"
require "timeout"
require "tty-prompt"

RSpec.describe Dot::Agent::PromptInput do
  let(:terminal) { PTY.open }
  let(:keyboard) { terminal.first }
  let(:screen) { terminal.last }
  let(:prompt) { TTY::Prompt.new(input: described_class.new(screen), output: StringIO.new, interrupt: :signal) }

  after { terminal.each { it.close unless it.closed? } }

  describe "with a person at the terminal" do
    before { keyboard.write("n\r") }

    it("reads the answer") { expect(Timeout.timeout(5) { prompt.yes?("Push?") }).to be(false) }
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
