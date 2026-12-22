# frozen_string_literal: true

require "open3"
require_relative "purging_home"

RSpec::Matchers.define_negated_matcher(:not_be_empty, :be_empty)

# Nothing is deleted before everything is safe, and what is safe can be put back.
RSpec.describe Dot::Agent::Purge::Backup do
  include_context "with a purging home"

  let(:options) { { reset: true, backup: true } }

  before do
    skill(".claude/skills/mine")
    file(".claude/skills/mine/run.sh", "run\n")
    File.chmod(0o755, at(".claude/skills/mine/run.sh"))
    skill(".agents/skills/shared")
    skill(".codex/skills/category/deep")
    link(".codex/skills/shared", "../../.agents/skills/shared")
  end

  it "holds everything, by agent and kind, links as links" do
    before = people
    purge
    expect(snapshot(backup).except("RESTORE.txt")).to eq(before)
  end

  it("is made before anything goes") do
    ready = []
    allow(FileUtils).to(receive(:remove_entry).and_wrap_original { |remove, path| path == root ? remove.call(path) : ready << File.exist?(File.join(backup, "RESTORE.txt")) })
    attempt
    expect(ready).to all(be(true)).and(not_be_empty)
  end

  it "says where it is before anything goes" do
    said = []
    allow(FileUtils).to(receive(:remove_entry).and_wrap_original { |remove, path| path == root ? remove.call(path) : said << output.include?("is copied to ~/.local/share/dot-agent/purge-backup/") })
    attempt
    expect(said).to all(be(true)).and(not_be_empty)
  end

  it "says where it is and how to restore it" do
    purge
    expect(output).to include("~/.local/share/dot-agent/purge-backup/", "    sh #{File.join(backup, "RESTORE.txt")}\n")
  end

  it "is restored by the commands it holds" do
    before = people
    purge
    system("/bin/sh", File.join(backup, "RESTORE.txt"), exception: true)
    expect(people).to eq(before)
  end

  it "is not restored over something that is there again" do
    purge
    skill(".claude/skills/mine", "newer")
    out, status = Open3.capture2e("/bin/sh", File.join(backup, "RESTORE.txt"))
    expect([File.read(at(".claude/skills/mine/SKILL.md")), out, status.exitstatus]).to match([/newer/, /not restored: .*mine is there already. Move it away/, 1])
    expect(File).to exist(at(".codex/skills/category/deep/SKILL.md"))
  end

  it "is not restored over what dota put there, and says so" do
    purge
    skill("dota/mine")
    link(".claude/skills/mine", at("dota/mine"))
    expect(Open3.capture2e("/bin/sh", File.join(backup, "RESTORE.txt")).first).to eq("not restored: #{at(".claude/skills/mine")} is there already. Move it away and run this again\n")
  end

  it "is not restored through a link that leads nowhere" do
    purge
    link(".claude/skills/mine", at("nowhere"))
    expect(Open3.capture2e("/bin/sh", File.join(backup, "RESTORE.txt")).first).to include("not restored: #{at(".claude/skills/mine")} is there already")
    expect(File).not_to exist(at("nowhere"))
  end

  it "keeps the permissions" do
    purge
    expect([backup, File.join(backup, ".claude/skills/mine/run.sh")].map { File.stat(it).mode & 0o777 }).to eq([0o700, 0o755])
  end

  it "never lands on an earlier one" do
    2.times do
      skill(".claude/skills/mine")
      described_class.create(paths:, plans: [], now: Time.at(0))
    end
    expect(Dir.children(File.dirname(backup)).size).to eq(2)
  end

  describe "when it fails" do
    # @return [void]
    def expect_nothing_lost
      before = people
      expect(attempt).to be_a(Dot::Agent::Error).and(have_attributes(exit_code: satisfy(&:positive?)))
      expect(people).to eq(before)
    end

    it "deletes nothing, for an unreadable file" do
      skip "root can read anything" if Process.uid.zero?
      allow(prompt).to receive(:yes?) { File.chmod(0, at(".claude/skills/mine/run.sh")).positive? }
      expect(attempt).to have_attributes(message: /the backup failed, so nothing was removed/)
      File.chmod(0o755, at(".claude/skills/mine/run.sh"))
      expect([people.size, backup]).to eq([5, nil])
    end

    it "deletes nothing, for something that changed since it was listed" do
      allow(prompt).to receive(:yes?) { !file(".claude/skills/mine/run.sh", "changed\n").nil? }
      attempt
      expect([people.size, File.read(at(".claude/skills/mine/run.sh")), backup]).to eq([5, "changed\n", nil])
    end

    it("deletes nothing, when the folder is a link") do
      link(".local/share/dot-agent/purge-backup", root)
      expect_nothing_lost
    end

    it("deletes nothing, when there is a file in the way") do
      file(".local/share/dot-agent/purge-backup", "in the way")
      expect_nothing_lost
    end

    it "deletes nothing, when the copy differs" do
      allow(FileUtils).to receive(:cp_r).and_wrap_original do |original, from, to, **options|
        original.call(from, to, **options)
        File.write(File.join(to, "SKILL.md"), "") if File.directory?(to) && !File.symlink?(to)
      end
      expect_nothing_lost
    end

    it "deletes nothing, when it is interrupted" do
      allow(FileUtils).to receive(:cp_r).and_raise(Interrupt)
      expect([attempt.class, people.size, backup]).to eq([Interrupt, 5, nil])
    end
  end
end
