# frozen_string_literal: true

require_relative "gathering_home"

# Several skills with one name, of which only one can be installed.
RSpec.describe Dot::Agent::Gather::Chooser do
  include_context "with a gathering home"

  let(:taken) { File.read(Dir.glob(File.join(profile, "src/vendor/skills/*/blah/SKILL.md")).first.to_s) }

  it "copies identical ones once" do
    [".claude", ".codex"].each { skill("#{it}/skills/blah") }
    gather
    expect(vendored.size).to eq(1)
  end

  it "takes the higher version, however old the file" do
    skill(".claude/skills/blah", "one", version: "1.10.0", description: "Blahs", time: old)
    skill(".codex/skills/blah", "two", version: "1.9.0", description: "Blahs", time: new)
    gather
    expect([taken, output]).to match([/one/, %r{taking ~/.claude/skills/blah, not ~/.codex/skills/blah: version 1.10.0 is newer than 1.9.0}])
  end

  it "reads a version as it is written, not as a number" do
    skill(".claude/skills/blah", "one", version: "1.10", description: "Blahs", time: old)
    skill(".codex/skills/blah", "two", version: "1.9", description: "Blahs", time: new)
    gather
    expect([taken, output]).to match([/one/, /version 1.10 is newer than 1.9/])
  end

  it "reads the version under metadata the same way" do
    { ".claude" => "1.10", ".codex" => "1.9" }.each do |folder, version|
      file("#{folder}/skills/blah/SKILL.md", "---\ndescription: Blahs\nmetadata:\n  version: #{version}\n---\n#{folder}\n")
    end
    gather
    expect(taken).to include(".claude")
  end

  it "goes by the date when one of them does not say its version" do
    skill(".claude/skills/blah", "one", version: "9.0", description: "Blahs", time: old)
    skill(".grok/skills/blah", "three", version: "8.0", description: "Blahs", time: old)
    skill(".codex/skills/blah", "two", description: "Blahs", time: new)
    gather
    expect([taken, output]).to match([/two/, /its SKILL.md was changed last/])
  end

  it "does not trust a bare number in a manifest, which has lost its last zero" do
    { ".grok" => ["1.10", new], ".agents" => ["1.9", old] }.each do |folder, (version, time)|
      file("#{folder}/plugins/pack/plugin.json", %({"name":"pack","description":"Packs","version":#{version}}), time:)
    end
    gather
    expect(output).to match(%r{taking ~/.grok/plugins/pack.*: its manifest was changed last})
  end

  it "takes the later SKILL.md when no version tells" do
    skill(".claude/skills/blah", "one", description: "Blahs", time: old)
    skill(".codex/skills/blah", "two", description: "Blahs", time: new)
    gather
    expect([taken, output]).to match([/two/, /its SKILL.md was changed last, on 2026/])
  end

  it "takes the later files when SKILL.md is the same" do
    [".claude", ".codex"].each { skill("#{it}/skills/blah", time: old) }
    { ".claude" => new, ".codex" => old }.each { |folder, time| file("#{folder}/skills/blah/run.sh", folder, time:) }
    gather
    expect([File.read(File.join(profile, "src/vendor/skills/claude/blah/run.sh")), output]).to match([".claude", /its files were changed last/])
  end

  it "asks when one is a fork by somebody else" do
    %w[ada bob].zip([".claude", ".codex"]).each { |author, folder| skill("#{folder}/skills/blah", author, description: "Same", author:) }
    expect(attempt).to be_a(Dot::Agent::Gather::Incomplete)
  end

  it "compares texts that are not UTF-8" do
    { ".claude" => "\xFF one\n", ".codex" => "\xFE two\nmore\n" }.each { |folder, text| file("#{folder}/skills/blah/SKILL.md", text) }
    expect(attempt).to be_a(Dot::Agent::Gather::Incomplete)
  end

  it "treats names that differ only in case as one" do
    skill(".claude/skills/Blah", "one\ntwo", description: "One")
    skill(".codex/skills/blah", "three\nfour", description: "Two")
    expect(attempt).to be_a(Dot::Agent::Gather::Incomplete)
  end

  describe "skills that are not the same" do
    before do
      %w[blah other third].each do |name|
        skill(".claude/skills/#{name}", "claude's #{name}\nand more", description: "One", time: old)
        skill(".codex/skills/#{name}", "codex's #{name}\nentirely", description: "Two", time: new)
      end
    end

    it("copies neither without a terminal") { expect([attempt, vendored]).to match([an_instance_of(Dot::Agent::Gather::Incomplete), []]) }

    it "lists them" do
      attempt
      expect(output).to include("blah not taken: ~/.claude/skills/blah and ~/.codex/skills/blah differ, and nobody is at a terminal")
    end

    it "names them in the error, whose status is 1" do
      expect(attempt).to have_attributes(message: /blah, other, third/, exit_code: 1)
    end

    context "with a dry run" do
      let(:options) { { dry_run: true } }
      let(:prompt) { answering }

      it("asks nothing and succeeds") { expect([attempt, output]).to match([nil, /blah: would ask which to keep/]) }
    end

    context "when lower case letters answer" do
      let(:prompt) { answering("b", "a", "what", "", "b") }

      it "asks about each, and again after a wrong answer" do
        gather
        expect(vendored).to eq(%w[skills/claude/other/SKILL.md skills/codex/blah/SKILL.md skills/codex/third/SKILL.md])
      end

      it "shows the choices" do
        gather
        expect(output).to include("  a. ~/.claude/skills/blah\n  b. ~/.codex/skills/blah\n")
      end
    end

    context "when a capital letter answers" do
      let(:prompt) { answering("a", "B") }

      it "answers every later one from that directory" do
        gather
        expect(vendored).to eq(%w[skills/claude/blah/SKILL.md skills/codex/other/SKILL.md skills/codex/third/SKILL.md])
      end

      it "asks no more" do
        gather
        expect(prompt).to have_received(:ask).twice
      end
    end

    context "when that directory's copy is also in another agent's" do
      let(:prompt) { answering("B", "a") }

      before do
        FileUtils.rm_rf([".claude", ".codex"].map { at("#{it}/skills/third") })
        [".claude", ".codex"].each { skill("#{it}/skills/other", "the same\nin both", description: "Same") }
        skill(".grok/skills/other", "grok's\nown", description: "Three")
      end

      it "still answers for it" do
        gather
        expect(prompt).to have_received(:ask).once
        expect(File.read(Dir.glob(File.join(profile, "src/vendor/skills/*/other/SKILL.md")).first)).to include("in both")
      end

      it "lists every place in the question" do
        described_class.new(reporter:, label: Dot::Agent::Sources::Labels.new(work: paths.work, home:), prompt: answering("a"), dry_run: false)
                       .call(Dot::Agent::Gather::Finder.new(paths:, runner: Dot::Agent::Sources::Runner.new).call.candidates.select { it.name == "other" })
        expect(output).to include("a. ~/.claude/skills/other (the same as ~/.codex/skills/other)\n  b. ~/.grok/skills/other")
      end
    end

    [[TTY::Reader::InputInterrupt], [EOFError]].each do |error|
      context "when the question ends in #{error.first}" do
        let(:prompt) { instance_double(TTY::Prompt).tap { allow(it).to receive(:ask).and_raise(*error) } }

        it("writes nothing") { expect { expect(attempt).to be_a(Interrupt) }.not_to(change { snapshot(profile) }) }
      end
    end

    context "when a real prompt has its input closed" do
      let(:prompt) { Dot::Agent::TerminalPrompt.new(input: File.open(File::NULL), output: StringIO.new) }

      it("copies nothing") { expect { expect(attempt).to be_a(Interrupt) }.not_to(change { snapshot(profile) }) }
    end

    context "when the terminal is gone" do
      let(:prompt) { answering(nil) }

      it("gives up") { expect(attempt).to be_a(Interrupt) }
    end
  end
end
