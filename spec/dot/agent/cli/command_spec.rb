# frozen_string_literal: true

require "fileutils"
require "tmpdir"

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
    let(:scratch_home) { Dir.mktmpdir("command-home-") }
    let(:scratch_environment) { { "HOME" => scratch_home, "XDG_CONFIG_HOME" => xdg_config_home } }
    let(:xdg_config_home) { nil }

    # Dir.home and Paths.default read the process environment, so the example
    # runs against a scratch home and puts the real values back afterwards.
    around do |example|
      saved = scratch_environment.keys.to_h { [it, ENV.fetch(it, nil)] }
      scratch_environment.each { |name, value| ENV[name] = value }
      example.run
    ensure
      saved.each { |name, value| ENV[name] = value }
      FileUtils.rm_rf(scratch_home)
    end

    before { run }

    it { expect(stdout.string).to eq("#{scratch_home}/.config/dot-agent/profile\n") }

    describe "with XDG_CONFIG_HOME set" do
      let(:xdg_config_home) { "/xdg-scratch" }

      it { expect(stdout.string).to eq("/xdg-scratch/dot-agent/profile\n") }
    end
  end

  describe "the reporter" do
    before { run }

    it { expect(stderr.string).to eq("  ✓ reported\n") }
  end
end
