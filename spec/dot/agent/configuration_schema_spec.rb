# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require "yaml"

RSpec.describe Dot::Agent::ConfigurationSchema do
  subject(:schema) { described_class.new(schema_path) }

  let(:resources) { File.expand_path("../../../resources", __dir__) }
  let(:schema_path) { File.join(resources, "configuration.schema.json") }
  let(:tmp) { Dir.mktmpdir("configuration-schema") }
  let(:config_path) { File.join(tmp, "configuration.yml") }
  let(:source) { { "name" => "up", "type" => "skills", "repo" => "git@example.com:x.git" } }
  let(:document) { { "sources" => [source] } }

  after { FileUtils.rm_rf(tmp) }

  describe "the committed example, which is the file everyone starts from" do
    subject(:violations) { schema.violations(YAML.safe_load_file(File.join(resources, "configuration.example.yml"))) }

    it { is_expected.to be_empty }
  end

  describe "#violations" do
    subject { schema.violations(document) }

    it { is_expected.to be_empty }

    describe "with a source of an unknown type" do
      let(:source) { super().merge("type" => "wat") }

      it { is_expected.to include("/sources/0/type enum") }
    end

    describe "with a key nothing reads" do
      let(:document) { { "sources" => [source], "misspelled" => true } }

      it { is_expected.to eq(["/misspelled schema"]) }
    end

    describe "with the document itself invalid" do
      let(:document) { "nonsense" }

      it { is_expected.to eq(["/ object"]) }
    end

    describe "with two sources of one name, in different spellings and repositories" do
      let(:document) { { "sources" => [source, source.merge("name" => "UP", "repo" => "git@example.com:y.git")] } }

      it { is_expected.to eq(["/sources duplicate-name"]) }
    end

    describe "with an anchor that Ruby would read per line" do
      let(:source) { { "name" => "up", "type" => "skills", "repo" => "git@example.com:x.git", "path" => "../x\nok" } }

      it { is_expected.to eq(["/sources/0/path pattern"]) }
    end
  end

  describe "#errors" do
    subject(:errors) { schema.errors(config_path) }

    describe "with a valid file" do
      before { File.write(config_path, YAML.dump(document)) }

      it { is_expected.to be_empty }
    end

    describe "with a file that breaks the schema" do
      before { File.write(config_path, YAML.dump("sources" => [source.merge("type" => "wat")])) }

      it { is_expected.not_to be_empty }
    end

    describe "without a file" do
      it { expect { errors }.to raise_error(Dot::Agent::ConfigError, /no configuration at #{Regexp.escape(config_path)}/) }
    end

    describe "with a file that is not YAML" do
      before { File.write(config_path, "sources: [unterminated\n") }

      it { expect { errors }.to raise_error(Dot::Agent::ConfigError, /is not valid YAML/) }
    end
  end

  # YAML has them and JSON does not. The library raises FloatDomainError on
  # one where the schema says "integer", which a schema of our own shows.
  describe "a number JSON cannot express" do
    let(:schema_path) { File.join(tmp, "schema.json") }

    before { File.write(schema_path, '{ "additionalProperties": { "items": { "properties": { "a/b": { "type": "integer" } } } } }') }

    { ".inf" => "Infinity", "-.inf" => "-Infinity", ".nan" => "NaN" }.each do |yaml, name|
      it "is a violation at its place: #{yaml}" do
        File.write(config_path, "hooks:\n  - a/b: 3\n  - a/b: #{yaml}\n")
        expect(schema.errors(config_path)).to eq(["/hooks/1/a~1b #{name} is not a JSON number"])
      end
    end
  end

  describe "a file with such a number, against the real schema" do
    before { File.write(config_path, "sources:\n  - name: up\n    type: skills\n    repo: .inf\n") }

    it { expect { schema.check!(config_path) }.to raise_error(Dot::Agent::ConfigError, %r{/sources/0/repo Infinity is not a JSON number}) }
  end

  describe "#check!" do
    subject(:check) { schema.check!(config_path) }

    describe "with a valid file" do
      before { File.write(config_path, YAML.dump(document)) }

      it { is_expected.to be_nil }
    end

    describe "with a file that breaks the schema" do
      before { File.write(config_path, YAML.dump("sources" => [source.merge("type" => "wat")])) }

      it { expect { check }.to raise_error(Dot::Agent::ConfigError, %r{#{Regexp.escape(config_path)} breaks the schema:\n  /}) }
    end
  end

  describe "#validate!" do
    subject(:validate) { schema.validate!(document) }

    it { is_expected.to be_nil }

    describe "with a document that breaks the schema" do
      let(:document) { { "sources" => [source.merge("type" => "wat")] } }

      it { expect { validate }.to raise_error(Dot::Agent::ConfigError, %r{the configuration breaks the schema:\n  /}) }
    end
  end
end
