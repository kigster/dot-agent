# frozen_string_literal: true

require "stringio"

RSpec.describe Dot::Agent::Launcher do
  subject(:status) { launcher.send(:run) }

  let(:launcher) { described_class.new(argv, StringIO.new, stdout, stderr, kernel) }
  let(:argv) { ["version"] }
  let(:stdout) { StringIO.new }
  let(:stderr) { StringIO.new }
  let(:kernel) { class_double(Kernel, exit: nil) }
  let(:command) { instance_double(Dry::CLI) }

  describe "#execute!" do
    before { launcher.execute! }

    it { expect(kernel).to have_received(:exit).with(0) }
  end

  describe "when the command raises a dot-agent error" do
    before do
      allow(Dry::CLI).to receive(:new).and_return(command)
      allow(command).to receive(:call).and_raise(Dot::Agent::ConfigError, "no configuration")
    end

    it { is_expected.to eq(78) }
    it { expect { status }.to change(stderr, :string).to("dota: no configuration\n") }
  end

  describe "when an error quotes a URL with a password" do
    before do
      allow(Dry::CLI).to receive(:new).and_return(command)
      allow(command).to receive(:call).and_raise(error, "cannot read https://alan:s3cret@example.com/x")
    end

    [Dot::Agent::ConfigError, ArgumentError].each do |raised|
      describe "in a #{raised}" do
        let(:error) { raised }

        it { expect { status }.to change(stderr, :string).to("dota: cannot read https://***@example.com/x\n") }
      end
    end
  end

  describe "when something prints around the streams it was given" do
    before do
      allow(Dry::CLI).to receive(:new).and_return(command)
      allow(command).to receive(:call) { [$stdout, $stderr].each { |io| io.puts("https://alan:s3cret@example.com/x") } }
    end

    it { expect { status }.to output("https://***@example.com/x\n").to_stdout }
    it { expect { status }.to output("https://***@example.com/x\n").to_stderr }

    it "puts both back" do
      before = [$stdout, $stderr]
      status
      expect([$stdout, $stderr]).to eq(before)
    end
  end

  # dry-cli quotes the whole command line when it cannot make sense of it.
  describe "a command line dry-cli refuses" do
    ["https://alan:s3cret@example.com/x", "https:/alan:s3cret@example.com/x", "alan:s3cret@example.com/x"].each do |url|
      [["local", "clone", url, "--bogus"], ["lcal", "clone", url], ["completion", url], ["install", "--skills=#{url}"],
       ["local", "clone", url, "--profile"], ["list", url]].each do |words|
        describe words.join(" ") do
          let(:argv) { words }

          it "prints no password" do
            expect { status }.not_to output(/s3cret/).to_stdout
            expect(stdout.string + stderr.string).not_to include("s3cret")
          end
        end
      end
    end

    describe "with an unknown option" do
      let(:argv) { ["local", "clone", "https://alan:s3cret@example.com/x", "--bogus"] }

      it { expect { status }.to change(stderr, :string).to(%r{https://\*\*\*@example\.com/x --bogus}) }
    end
  end

  describe "when the command raises anything else" do
    before do
      allow(Dry::CLI).to receive(:new).and_return(command)
      allow(command).to receive(:call).and_raise(ArgumentError, "bad")
    end

    it { is_expected.to eq(1) }
    it { expect { status }.to change(stderr, :string).to("dota: bad\n") }

    describe "with --verbose" do
      let(:argv) { ["install", "--verbose"] }

      it { expect { status }.to change(stderr, :string).to(/launcher_spec/) }
    end
  end

  describe "while the command runs" do
    let(:stdin) { StringIO.new("y\n") }
    let(:launcher) { described_class.new(argv, stdin, stdout, stderr, kernel) }
    let(:seen) { [] }

    before do
      allow(Dry::CLI).to receive(:new).and_return(command)
      allow(command).to receive(:call) { seen << $stdin }
      status
    end

    it { expect(seen).to eq([stdin]) }
    it { expect($stdin).not_to be(stdin) }
  end

  describe "when dry-cli exits by itself, after help or a usage error" do
    before do
      allow(Dry::CLI).to receive(:new).and_return(command)
      allow(command).to receive(:call).and_raise(SystemExit.new(3))
    end

    it { is_expected.to eq(3) }
  end

  describe "when the user interrupts" do
    before do
      allow(Dry::CLI).to receive(:new).and_return(command)
      allow(command).to receive(:call).and_raise(Interrupt)
    end

    it { is_expected.to eq(130) }
  end

  describe "the error exit codes" do
    subject { [Dot::Agent::Error, Dot::Agent::UsageError, Dot::Agent::Interrupted].map { it.new.exit_code } }

    it { is_expected.to eq([1, 64, 130]) }
  end
end
