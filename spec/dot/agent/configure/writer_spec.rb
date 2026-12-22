# frozen_string_literal: true

require "date"
require "stringio"
require "tmpdir"
require "yaml"

RSpec.describe Dot::Agent::Configure::Writer do
  subject(:write) { described_class.new(paths:, reporter:, extras:, today: Date.new(2026, 12, 21)).call(configuration) }

  let(:root) { Dir.mktmpdir("configure-writer-") }
  let(:paths) { Dot::Agent::Paths.default(env: { "XDG_CONFIG_HOME" => File.join(root, "xdg") }, home: root) }
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:example) { { "agents" => [], "executables" => [], "sources" => [] } }
  let(:extras) { Dot::Agent::Configure::Extras.new(shipped: [example], agents: %w[claude]) }
  let(:configuration) { example }
  let(:file) { paths.config_file }
  let(:backups) { Dir.glob("#{file}.backup.on.*") }
  let(:config_dir) { File.dirname(file) }

  before { FileUtils.mkdir_p(config_dir) }

  after { FileUtils.remove_entry(root) }

  describe "with no configuration there" do
    before { write }

    it { expect(YAML.safe_load_file(file)).to eq(configuration) }
    it { expect(File).to exist(File.join(config_dir, "configuration.schema.json")) }
    it { expect(backups).to be_empty }
    it("leaves no temporary file") { expect(Dir.children(config_dir)).to contain_exactly("configuration.yml", "configuration.schema.json") }
  end

  describe "run twice with the same configuration" do
    before do
      described_class.new(paths:, reporter:).call(configuration)
      write
    end

    it("backs nothing up") { expect(backups).to be_empty }
    it { expect(err.string).to include("already holds this configuration") }
  end

  describe "over a different configuration" do
    let(:before_text) { "sources: []\nagents: []\nexecutables: []\n# mine\n" }

    before do
      File.write(file, before_text)
      write
    end

    it { expect(backups.map { File.read(it) }).to eq([before_text]) }
    it { expect(err.string).to include("saved the configuration that was there as configuration.yml.backup.on.2026-12-21") }
    it { expect(err.string).not_to include("sections the shipped one does not") }
  end

  describe "over a configuration with sections added by hand" do
    before do
      File.write(file, YAML.dump(example.merge("sources" => [{ "name" => "mine" }], "notes" => "x")))
      write
    end

    it { expect(err.string).to include("sections the shipped one does not: notes, sources/mine") }
    it { expect(err.string).to include("they stay only in ~/xdg/dot-agent/profile/config/configuration.yml.backup.on.2026-12-21") }
  end

  describe "over a file that is not YAML" do
    before do
      File.write(file, "sources: [\n")
      write
    end

    it { expect(backups.size).to eq(1) }
    it { expect(YAML.safe_load_file(file)).to eq(configuration) }
  end

  describe "when the new file cannot be written" do
    let(:old_text) { "sources: []\n" }

    before do
      File.write(file, old_text)
      allow(File).to receive(:write).and_call_original
      allow(File).to receive(:write).with(/\.configuration\.yml\.\d+\.tmp\z/, anything).and_raise(Errno::ENOSPC)
    end

    it { expect { write }.to raise_error(Errno::ENOSPC) }

    it "keeps the configuration that was there" do
      expect { write }.to raise_error(Errno::ENOSPC)
      expect(File.read(file)).to eq(old_text)
    end
  end
end
