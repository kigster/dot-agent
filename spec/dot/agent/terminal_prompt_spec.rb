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

  # One write is one paste: Ruby reads all of it for the first answer.
  describe "with a paste into the question before" do
    # No `subject`: RSpec would lock the `let`s the other thread reads.
    #
    # @return [Array] the answer to each question
    def answers = Timeout.timeout(5) { [prompt.ask("Name?"), prompt.ask("Machine?"), prompt.yes?("Push?")] }

    let!(:person) do
      Thread.new do
        { "Name?" => "Alan Turing\rBombe\ry\r", "Push?" => "n\r" }.each do |question, keys|
          sleep 0.02 until output.string.include?(question)
          sleep 0.1
          keyboard.write(keys)
        end
      end
    end

    after { person.kill.join }

    it("gives the text answers all of it, and the yes-or-no question none") { expect(answers).to eq(["Alan Turing", "Bombe", false]) }
  end

  { "a menu" => ->(prompt) { prompt.select("Which?", %w[a b]) }, "a multiple choice" => ->(prompt) { prompt.multi_select("Which?", %w[a b]) },
    "a text question" => ->(prompt) { prompt.ask("Name?") }, "a yes-or-no question" => ->(prompt) { prompt.yes?("Push?") },
    "a no-or-yes question" => ->(prompt) { prompt.no?("Stop?") } }.each do |what, ask|
    # With echo on, the terminal would take Ctrl-Z itself and suspend dota.
    describe "each time it draws #{what}" do
      let(:echoes) { [] }
      let(:output) { StringIO.new.tap { |io| io.define_singleton_method(:write, &watch) } }
      let(:watch) do
        terminal = screen
        seen = echoes
        lambda do |text|
          seen << terminal.echo?
          StringIO.instance_method(:write).bind_call(self, text)
        end
      end

      before do
        person = Thread.new(keyboard) { |keys| sleep(0.3) && keys.write("\r") }
        Timeout.timeout(5) { ask.call(prompt) }
        person.join
      end

      it "takes every key itself, gives the terminal back as it was", :aggregate_failures do
        expect(echoes.uniq).to eq([false])
        expect(screen).to be_echo
      end
    end

    describe "when the terminal hangs up at #{what}" do
      before do
        screen
        keyboard.close
      end

      it { expect { Timeout.timeout(5) { ask.call(prompt) } }.to raise_error(EOFError) }
    end
  end
end
