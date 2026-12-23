# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::Sources::Commits do
  subject(:commits) { described_class.load(profile) }

  let(:profile) { File.realpath(Dir.mktmpdir("commits")) }
  let(:file) { File.join(profile, "config/source-commits.csv") }
  let(:repo) { "https://alan:s3cret@git.example.com/up.git" }
  let(:source) { Dot::Agent::Sources::Source.from_yaml("name" => "up", "type" => "skills", "repo" => repo) }
  let(:older) { "a" * 40 }
  let(:newer) { "b" * 40 }

  before { FileUtils.mkdir_p(File.dirname(file)) }
  after { FileUtils.rm_rf(profile) }

  # @param rows [Array<String>] without their newline
  # @return [void]
  def write(*rows) = File.write(file, "source,repo,commit,recorded_at\n#{rows.map { "#{it}\n" }.join}")

  # @param commit [String]
  # @param time [String]
  # @param address [String]
  # @param name [String]
  # @return [String]
  def row(commit, time, address: "https://***@git.example.com/up.git", name: "up") = "#{name},#{address},#{commit},#{time}"

  it("has nothing without a file") { expect(commits.of(source)).to be_nil }

  describe "a commit it records" do
    before do
      commits.record(source, older)
      commits.save([source])
    end

    it("is read back") { expect(described_class.load(profile).of(source)).to eq(older) }
    it("keeps no password") { expect(File.read(file)).to match(%r{^up,https://\*\*\*@git\.example\.com/up\.git,#{older},\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$}) }
    it("brings the merge rule") { expect(File.read(File.join(profile, ".gitattributes"))).to eq("config/source-commits.csv merge=union\n") }

    it "changes nothing when it is recorded again" do
      commits.record(source, older)
      expect(commits.change?([source])).to be(false)
    end

    it "goes with its source" do
      commits.save([])
      expect(File.read(file)).to eq("source,repo,commit,recorded_at\n")
    end
  end

  it "writes no file for a profile without repositories" do
    expect(commits.change?([])).to be(false)
  end

  describe "the rows of two machines" do
    it "count from the one recorded last, whatever their order", :aggregate_failures do
      rows = [row(newer, "2026-03-01T00:00:00Z"), row(older, "2026-04-01T00:00:00Z")]
      [rows, rows.reverse].each do |order|
        write(*order)
        expect(described_class.load(profile).of(source)).to eq(older)
      end
    end

    it "are told apart by the commit when they were recorded in one second, whatever their order", :aggregate_failures do
      rows = [newer, older].map { row(it, "2026-03-01T00:00:00Z") }
      [rows, rows.reverse].each do |order|
        write(*order)
        expect(described_class.load(profile).of(source)).to eq(newer)
      end
    end

    describe "of one second, when the one that lost is the newest" do
      let(:tied) { [newer, older].map { row(it, "2026-03-01T00:00:00Z") } }

      before do
        write(*tied)
        refresh
        File.write(file, tied.map { "#{it}\n" }.join, mode: "a")
        refresh
      end

      # @return [void]
      def refresh
        described_class.load(profile).tap { it.record(source, older) }.save([source])
      end

      it("are settled for good by a refresh, after another merge too") { expect(File.read(file)).to match(/\A.*\nup,[^,]*,#{older},.*\n\z/) }
    end

    it "become one row" do
      write(row(newer, "2026-03-01T00:00:00Z"), "source,repo,commit,recorded_at", row(older, "2026-04-01T00:00:00Z"))
      commits.save([source])
      expect(File.read(file)).to eq("source,repo,commit,recorded_at\n#{row(older, "2026-04-01T00:00:00Z")}\n")
    end
  end

  # A machine whose clock is wrong must not decide for ever.
  ["2999-01-01T00:00:00Z", "9999-12-31T23:59:59Z"].each do |future|
    it "lets a commit recorded now win over one recorded in #{future[0, 4]}, after a merge too" do
      write(row(older, future))
      commits.record(source, newer)
      commits.save([source])
      File.write(file, "#{row(older, future)}\n", mode: "a")
      expect(described_class.load(profile).of(source)).to eq(newer)
    end
  end

  # There is no later second to give it: the new row takes the place of the old.
  describe "a commit recorded after the last second of 9999" do
    before do
      write(row(newer, "9999-12-31T23:59:59Z"))
      commits.record(source, older)
      commits.save([source])
    end

    it("wins, though its commit sorts first") { expect(described_class.load(profile).of(source)).to eq(older) }
    it("is written in a year of four digits") { expect(File.read(file)).to end_with(",#{older},9999-12-31T23:59:59Z\n") }
  end

  it "has nothing for a source whose address changed" do
    write(row(older, "2026-03-01T00:00:00Z", address: "https://git.example.com/before.git"))
    expect(commits.of(source)).to be_nil
  end

  {
    "no header" => "up,x,#{"a" * 40},2026-01-01T00:00:00Z\n",
    "a commit that is an option" => "source,repo,commit,recorded_at\nup,x,--upload-pack=evil,2026-01-01T00:00:00Z\n",
    "a short commit" => "source,repo,commit,recorded_at\nup,x,abc123,2026-01-01T00:00:00Z\n",
    "a name that is a path" => "source,repo,commit,recorded_at\n../up,x,#{"a" * 40},2026-01-01T00:00:00Z\n",
    "a time that is none" => "source,repo,commit,recorded_at\nup,x,#{"a" * 40},2026-13-45T00:00:00Z\n",
    "a year of five digits" => "source,repo,commit,recorded_at\nup,x,#{"a" * 40},10000-01-01T00:00:00Z\n",
    "a column too many" => "source,repo,commit,recorded_at\nup,x,#{"a" * 40},2026-01-01T00:00:00Z,more\n",
    "a quote that never ends" => "source,repo,commit,recorded_at\n\"up,x\n"
  }.each do |what, text|
    it "refuses a file with #{what}" do
      File.write(file, text)
      expect { commits }.to raise_error(Dot::Agent::ConfigError, /source-commits\.csv is not a list of commits dota wrote \(line \d\)/)
    end
  end

  it "refuses a file in conflict, and says how to settle it" do
    write("<<<<<<< HEAD", row(older, "2026-03-01T00:00:00Z"), "=======", row(newer, "2026-04-01T00:00:00Z"), ">>>>>>> theirs")
    expect { commits }.to raise_error(Dot::Agent::ConfigError, /merge conflict.*the one recorded last/)
  end

  it "refuses a link" do
    File.symlink("/etc/hosts", file)
    expect { commits }.to raise_error(Dot::Agent::ConfigError, /symbolic link/)
  end
end
