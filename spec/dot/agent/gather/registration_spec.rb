# frozen_string_literal: true

require_relative "gathering_home"

# What `dota local gather` promises about somebody's configuration.
RSpec.describe Dot::Agent::Gather::Registration do
  include_context "with a gathering home"

  let(:file_before) { "# mine\n#{configuration}" }
  let(:backups) { Dir.glob("#{paths.config_file}.backup.on.*") }

  before do
    File.write(paths.config_file, file_before)
    skill(".claude/skills/fine")
  end

  it "keeps the old file beside the new one" do
    gather
    expect(backups.map { File.read(it) }).to eq([file_before])
  end

  it "keeps the file's mode" do
    File.chmod(0o600, paths.config_file)
    gather
    expect(File.stat(paths.config_file).mode & 0o777).to eq(0o600)
  end

  it "writes nothing that `install` would refuse" do
    allow(Dot::Agent::Gather::ConfigurationText).to receive(:new).and_return(instance_double(Dot::Agent::Gather::ConfigurationText, add_sources: "sources: nope\n"))
    expect { expect(attempt).to be_a(Dot::Agent::ConfigError) }.not_to(change { snapshot(profile) })
  end

  it "holds what it adds against the schema as well as the installer's rules" do
    allow(Dot::Agent::ConfigurationSchema).to receive(:new)
      .and_return(instance_double(Dot::Agent::ConfigurationSchema, check!: nil).tap { allow(it).to receive(:validate!).and_raise(Dot::Agent::ConfigError, "refused") })
    expect { expect(attempt).to be_a(Dot::Agent::ConfigError) }.not_to(change { snapshot(profile) })
  end

  it "holds what it adds against the installer's rules as well as the schema" do
    allow(Dot::Agent::Sources).to receive(:validate).and_raise(Dot::Agent::ConfigError, "refused")
    expect { expect(attempt).to be_a(Dot::Agent::ConfigError) }.not_to(change { snapshot(profile) })
  end

  it "does not write over an edit made meanwhile" do
    allow(Dot::Agent::Copier::Tree).to receive(:copy).and_wrap_original do |copy, *arguments|
      File.write(paths.config_file, "# edited\n#{file_before}")
      copy.call(*arguments)
    end
    expect([attempt, File.read(paths.config_file), backups]).to match([an_instance_of(Dot::Agent::ConfigError), start_with("# edited"), []])
  end

  it "does not write over a skill that appeared meanwhile" do
    allow(Dot::Agent::Gather::Inventory).to receive(:open).and_wrap_original do |open, *arguments, &block|
      skill(".config/dot-agent/profile/src/vendor/skills/claude/fine", "theirs")
      open.call(*arguments, &block)
    end
    expect([attempt&.message, File.read(File.join(profile, "src/vendor/skills/claude/fine/SKILL.md"))]).to match([/appeared while gathering/, /theirs/])
  end

  describe "a list it cannot add to" do
    let(:configuration) { "agents: []\nsources: [\n]\n" }

    it("copies nothing") { expect { expect(attempt).to be_a(Dot::Agent::ConfigError) }.not_to(change { snapshot(profile) }) }
    it("says what to add") { expect(attempt.message).to include("Nothing was copied", "local: src/vendor/skills") }

    it "takes the skills once somebody has added it" do
      File.write(paths.config_file, "agents: []\nsources: [\n  {name: vendor-skills, type: skills, local: src/vendor/skills}\n]\n")
      expect([attempt, vendored]).to eq([nil, %w[skills/claude/fine/SKILL.md]])
    end
  end

  describe "a source that was narrowed" do
    let(:configuration) { "agents: [{name: claude}]\nsources:\n  - name: vendor-skills\n    type: skills\n    local: src/vendor/skills\n    #{narrowed}\n" }

    { "include_skills: /pdf/" => %r{leave out fine: vendor-skills has include_skills /pdf/}, "agents: [codex]" => /leave out fine: vendor-skills is only for some agents/ }.each do |rule, message|
      context "with #{rule}" do
        let(:narrowed) { rule }

        it "names what `install` will leave out" do
          gather
          expect(output).to match(message)
        end
      end
    end

    ["include_skills: /fine/", "agents: [claude]"].each do |rule|
      context "with #{rule}" do
        let(:narrowed) { rule }

        it "says nothing when it is let in" do
          gather
          expect(output).not_to include("leave out")
        end
      end
    end

    context "when an earlier run copied it" do
      let(:narrowed) { "include_skills: /pdf/" }

      it "says so again" do
        2.times { Dot::Agent::Gather.new(paths:, reporter:, prompt:).call }
        expect(output.scan("leave out fine").size).to eq(2)
      end
    end
  end

  # Every configuration `configure` can start a profile from.
  shipped = Dot::Agent::Paths.default(env: {}).resources.then { Dir[File.join(it, "configuration.example.yml"), File.join(it, "configurations/*.yml")] }
  shipped.each do |start|
    describe "a profile that started from #{File.basename(start)}" do
      let(:configuration) { File.read(start, encoding: "UTF-8") }
      let(:added) { ["", "  # Copied into the profile by `dota local gather`.", "  - name: vendor-skills", "    type: skills", "    local: src/vendor/skills"] }

      it "gains one source, and keeps every line it had" do
        gather
        expect((File.readlines(paths.config_file, chomp: true, encoding: "UTF-8") - file_before.lines(chomp: true)) - added).to be_empty
      end

      it "still has all of its lines, in order" do
        gather
        expect(file_before.lines.reject { it.strip.empty? } - File.readlines(paths.config_file, encoding: "UTF-8")).to be_empty
      end

      it "has the source last" do
        gather
        expect(sources).to eq([*YAML.safe_load(file_before)["sources"], { "name" => "vendor-skills", "type" => "skills", "local" => "src/vendor/skills" }])
      end
    end
  end
end
