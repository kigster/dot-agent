# frozen_string_literal: true

RSpec.describe Dot::Agent::SharedFiles do
  let(:path) { "config/file-manifest.csv" }
  let(:header) { "path,sha256,source\n" }

  # A file dota writes and git merges, but which is not on the list, would stop a pull.
  it "lists every file the profile template tells git to merge" do
    rules = File.readlines(File.join(Dot::Agent::Paths.default.resources, "profile/.gitattributes"), chomp: true)
    expect(rules).to match_array(described_class::TABLES.keys.map { "#{it} merge=union" })
  end

  describe ".merge" do
    subject { described_class.merge(path, base:, here:, there:) }

    let(:base) { "#{header}a,1,up\nb,1,up\n" }
    let(:here) { "#{header}b,1,up\nc,1,up\n" }
    let(:there) { "#{header}a,1,up\nb,2,up\n" }

    it("drops what either side took out, and keeps what either added") { is_expected.to eq("#{header}b,2,up\nc,1,up\n") }

    describe "a row both sides changed" do
      let(:here) { "#{header}a,1,up\nb,3,up\n" }

      it("is there twice") { is_expected.to eq("#{header}a,1,up\nb,2,up\nb,3,up\n") }
    end

    describe "when it is done again with its own result" do
      let(:here) { "#{header}b,2,up\nc,1,up\n" }

      it("changes nothing") { is_expected.to eq(here) }
    end

    describe "names that need quotes" do
      let(:here) { "#{header}\"a \"\"b\"\", c\",1,up\na,1,up\nb,1,up\n" }

      it("are sorted as dota writes them") { is_expected.to eq("#{header}a,1,up\n\"a \"\"b\"\", c\",1,up\nb,2,up\n") }
    end

    describe "without the file on one side" do
      let(:there) { nil }

      it("keeps the other's") { is_expected.to eq(here) }
    end
  end

  describe ".ours?" do
    it("takes text that is not UTF-8 for the person's") { expect(described_class.ours?(path, header, "#{header}\xFF,1,up\n")).to be(false) }
    it("takes a deleted table for dota's, which writes it again") { expect(described_class.ours?(path, header, nil)).to be(true) }
    it("takes a rule taken out of .gitattributes for the person's") { expect(described_class.ours?(".gitattributes", "#{path} merge=union\n", nil)).to be(false) }
  end

  describe ".sweep" do
    subject(:left) { Dir.children(File.join(profile, "config")).sort }

    let(:profile) { Dir.mktmpdir("shared-files") }
    let(:scratch) { ".file-manifest.csv.dot-agent-99999999" }

    before { FileUtils.mkdir_p(File.join(profile, "config")) }
    after { FileUtils.remove_entry(profile) }

    context "with the file a killed run left" do
      before do
        File.write(File.join(profile, "config", scratch), "rows")
        described_class.sweep(profile)
      end

      it { is_expected.to be_empty }
    end

    context "with a folder of that name" do
      before do
        FileUtils.mkdir_p(File.join(profile, "config", scratch, "mine"))
        described_class.sweep(profile)
      end

      it { is_expected.to eq([scratch]) }
    end

    context "with a link of that name" do
      before do
        File.symlink("elsewhere", File.join(profile, "config", scratch))
        described_class.sweep(profile)
      end

      it { is_expected.to eq([scratch]) }
    end
  end

  describe ".leftover?" do
    it { expect(described_class.leftover?("config/.file-manifest.csv.dot-agent-12")).to be(true) }
    it { expect(described_class.leftover?("..gitattributes.dot-agent-12")).to be(true) }
    it { expect(described_class.leftover?("config/.notes.csv.dot-agent-12")).to be(false) }
  end
end
