# frozen_string_literal: true

RSpec.describe Dot::Agent::CLI::Command do
  let(:probe) do
    Class.new(described_class) do
      desc "Report what the shared helpers return"

      def call(profile: nil, **)
        out.puts(paths(profile:).profile)
        reporter.ok("reported")
      end
    end
  end
  let(:grandchild) { Class.new(probe) }
  let(:registry) do
    command = probe
    Module.new do
      extend Dry::CLI::Registry

      register "probe", command
    end
  end
  let(:stdout) { StringIO.new }
  let(:stderr) { StringIO.new }

  # @param arguments [Array<String>]
  # @return [void]
  def run(*arguments) = Dry::CLI.new(registry).call(arguments: ["probe", *arguments], out: stdout, err: stderr)

  describe "the shared flags" do
    subject(:options) { probe.options.to_h { [it.name, it] } }

    it { is_expected.to include(:profile, :verbose) }
    it { expect(options[:verbose].aliases).to eq(["-v"]) }
    it { expect(options[:verbose].default).to be(false) }

    describe "on a grandchild" do
      subject(:names) { grandchild.options.map(&:name) }

      it { is_expected.to eq(names.uniq) }
    end
  end

  describe "--profile" do
    before { run("--profile", "somewhere/else") }

    it { expect(stdout.string).to eq("#{File.expand_path("somewhere/else")}\n") }
  end

  describe "without --profile" do
    before { run }

    it { expect(stdout.string).to eq("#{Dot::Agent::Paths.default.profile}\n") }
  end

  describe "the reporter" do
    before { run }

    it { expect(stderr.string).to eq("  ✓ reported\n") }
  end
end
