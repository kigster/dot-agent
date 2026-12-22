# frozen_string_literal: true

require "date"
require "fileutils"
require "tmpdir"

RSpec.describe Dot::Agent::BackupName do
  subject(:name) { described_class.free(target, today: Date.new(2026, 12, 15)) }

  let(:tmp) { Dir.mktmpdir("backup-name") }
  let(:target) { File.join(tmp, "AGENTS.md") }

  after { FileUtils.rm_rf(tmp) }

  it { is_expected.to eq("#{target}.backup.on.2026-12-15") }

  describe "when that name is taken by a file" do
    before { File.write("#{target}.backup.on.2026-12-15", "saved") }

    it { is_expected.to eq("#{target}.backup.on.2026-12-15-2") }
  end

  describe "when the first names are taken, one of them by a dangling link" do
    before do
      File.write("#{target}.backup.on.2026-12-15", "saved")
      File.symlink("nowhere", "#{target}.backup.on.2026-12-15-2")
    end

    it { is_expected.to eq("#{target}.backup.on.2026-12-15-3") }
  end

  describe "with today's date by default" do
    subject { described_class.free(target) }

    it { is_expected.to eq("#{target}.backup.on.#{Date.today.iso8601}") }
  end

  describe ".taken" do
    subject { described_class.taken(target).map { File.basename(it) } }

    it("is empty when there are none") { is_expected.to eq([]) }
    it("is empty when the folder is gone") { expect(described_class.taken(File.join(tmp, "gone/AGENTS.md"))).to eq([]) }

    describe "with two, and names that only look like one" do
      before do
        %w[AGENTS.md.backup.on.2026-12-15-2 AGENTS.md.backup.on.2026-12-15 AGENTS.md AGENTS.md.backup.on.monday
           MY-AGENTS.md.backup.on.2026-12-15].each { File.write(File.join(tmp, it), "") }
      end

      it { is_expected.to eq(%w[AGENTS.md.backup.on.2026-12-15 AGENTS.md.backup.on.2026-12-15-2]) }
    end
  end
end
