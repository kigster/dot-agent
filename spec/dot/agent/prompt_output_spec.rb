# frozen_string_literal: true

require "stringio"

RSpec.describe Dot::Agent::PromptOutput do
  subject(:written) { stream.string }

  let(:stream) { StringIO.new.tap { |io| io.define_singleton_method(:tty?, &-> { true }) } }
  let(:output) { described_class.new(stream) }

  before do
    output.print("a", "\n")
    output.puts("b", "c\r\n")
    output << "d\n" << "e"
  end

  it("returns to the first column on each new line") { is_expected.to eq("a\r\nb\r\nc\r\nd\r\ne") }

  describe "in front of a file" do
    let(:stream) { StringIO.new }

    it("changes nothing") { is_expected.to eq("a\nb\nc\r\nd\ne") }
  end
end
