# frozen_string_literal: true

require "pty"
require "stringio"
require_relative "../../support/output_guard"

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

  # Compressed data holds runs of bytes that look like the password of a URL.
  describe "write_verbatim" do
    let(:bytes) { (0..255).to_a.pack("C*") + "\xFFa//\x80x@ https://alan:s3cret@host/x".b }

    it("changes no byte") { expect { stream.write_verbatim(bytes) }.to change(io, :string).to(bytes) }
    it("says how much it wrote") { expect(stream.write_verbatim(bytes)).to eq(bytes.bytesize) }
    it("differs from write, which masks them") { expect { stream.write(bytes) }.to change(io, :string).to(satisfy { it.b != bytes }) }
  end

  # One character at a time, or at an offset, there is no URL to recognise.
  %i[putc pwrite].each do |name|
    describe name.to_s do
      let(:io) { File.open(File::NULL, "w") }

      after { io.close }

      it("is not offered") { expect(stream).not_to respond_to(name) }
      it { expect { stream.public_send(name, "x", 0) }.to raise_error(NoMethodError, /#{name}/) }
    end
  end

  describe "the library" do
    let(:library) { File.expand_path("../../../lib", __dir__) }
    let(:offences) do
      Dir.glob("**/*.rb", base: library).flat_map do |file|
        OutputGuard.offences(File.read(File.join(library, file))).map { "#{file}:#{it}" }
      end
    end

    # The launcher puts the masked streams in the globals, and the old ones back.
    # The document `concept explain` saves ships with the gem, so it holds no secret.
    it "prints nothing around it" do
      expect(offences.grep_v(%r{\Adot/agent/launcher\.rb:\d+: \$std(?:out|err)\b})
                     .grep_v(%r{\Adot/agent/concept/destination\.rb:\d+: out\.write_verbatim\(})).to be_empty
    end
  end

  describe OutputGuard do
    ["STDOUT.puts x", "::STDERR.write(x)", "$stderr = File.open(x)", "$stdin, $stdout = a, b", "out.putc(x)", "err.pwrite(x, 0)",
     "IO.copy_stream(file, out)", "out.write_verbatim(x)", "out.__getobj__.puts(x)", "IO.for_fd(1).puts(x)",
     "$stdout.to_io.puts(x)", "$stderr.to_io.puts(x)", "$stdout.reopen(file)", "$stderr.reopen(file)"].each do |code|
      it("reports #{code}") { expect(described_class.offences(code)).not_to be_empty }
    end

    ["out.puts x", "$stdout.puts x", "# STDOUT", %(say("STDOUT")), "def write(x) = __getobj__.write(x)"].each do |code|
      it("allows #{code}") { expect(described_class.offences(code)).to be_empty }
    end
  end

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
