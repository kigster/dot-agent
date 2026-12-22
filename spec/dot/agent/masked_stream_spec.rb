# frozen_string_literal: true

require "pty"
require "stringio"

RSpec.describe Dot::Agent::MaskedStream do
  subject(:written) { io.string }

  let(:io) { StringIO.new }
  let(:stream) { described_class.new(io, addresses:) }
  let(:addresses) { [] }
  let(:url) { "https://alan:s3cret@host/x" }

  {
    "puts" => [->(to, url) { to.puts(url, [url]) }, "https://***@host/x\nhttps://***@host/x\n"],
    "puts of nothing" => [->(to, _url) { to.puts }, "\n"],
    "print" => [->(to, url) { to.print("a ", url) }, "a https://***@host/x"],
    "write" => [->(to, url) { to.write("a ", url) }, "a https://***@host/x"],
    "<<" => [->(to, url) { to << "a " << url }, "a https://***@host/x"],
    "printf" => [->(to, url) { to.printf("%s!", url) }, "https://***@host/x!"],
    "syswrite" => [->(to, url) { to.syswrite(url) }, "https://***@host/x"],
    "write_nonblock" => [->(to, url) { to.write_nonblock(url) }, "https://***@host/x"],
    "colours and cursor moves" => [->(to, _url) { to.print("\e[32m✓\e[0m\e[2K\r") }, "\e[32m✓\e[0m\e[2K\r"]
  }.each do |name, (call, expected)|
    describe name do
      before { call.call(stream, url) }

      it { is_expected.to eq(expected) }
    end
  end

  it("says how much it was given, as IO#write does") { expect(stream.write(url)).to eq(url.bytesize) }

  describe "an address from the command line that no pattern finds in running text" do
    let(:addresses) { ["alan:s3cret@host/x"] }

    before { stream.puts("called with alan:s3cret@host/x --bogus") }

    it { is_expected.to eq("called with ***@host/x --bogus\n") }
  end

  describe "in front of a terminal" do
    subject(:stream) { described_class.new(terminal.last) }

    let(:terminal) { PTY.open }

    after { terminal.each(&:close) }

    it { is_expected.to be_tty }
    its(:fileno) { is_expected.to eq(terminal.last.fileno) }
    its(:winsize) { is_expected.to eq(terminal.last.winsize) }
  end

  it("is no terminal in front of a file") { expect(stream).not_to be_tty }
end
