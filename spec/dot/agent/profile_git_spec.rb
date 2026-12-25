# frozen_string_literal: true

require "tmpdir"

# What a push would send, read back from git: every version of every file in
# the commits `origin` lacks, and their bytes, all from one `git cat-file` where they fit.
RSpec.describe Dot::Agent::ProfileGit do
  subject(:git) { described_class.new(directory: profile, runner:) }

  let(:profile) { File.realpath(Dir.mktmpdir("profile-git")) }
  let(:calls) { [] }
  let(:runner) do
    seen = calls
    Class.new(Dot::Agent::Sources::Runner) do
      define_method(:capture) do |*argv, **options|
        seen << [argv, options[:stdin]]
        super(*argv, **options)
      end
    end.new
  end
  let(:versions) { git.unpushed_files }
  let(:contents) { [].tap { |found| git.each_content(versions) { |version, bytes| found << [version, bytes] } } }
  let(:cat_files) { calls.select { |argv, _| argv.include?("--batch") } }

  before do
    HermeticGit.git(profile, "init", "--quiet", "--initial-branch", "main")
    files.each { |name, bytes| write(name, bytes) }
    HermeticGit.commit_all(profile, "Add")
  end

  after { FileUtils.rm_rf(profile) }

  # @param relative [String]
  # @param bytes [String]
  # @return [void]
  def write(relative, bytes)
    FileUtils.mkdir_p(File.dirname(File.join(profile, relative)))
    File.binwrite(File.join(profile, relative), bytes)
  end

  # A real process in the place of `git cat-file`, so that its status is a real one.
  #
  # @param printed [String] on stdout
  # @param said [String] on stderr
  # @param ending [String] how the shell ends
  # @return [Dot::Agent::Sources::Runner]
  def failing_runner(printed, said, ending)
    script = "printf '%s' \"$1\"; printf '%s' \"$2\" >&2; #{ending}"
    Class.new(Dot::Agent::Sources::Runner) do
      define_method(:capture) do |*argv, **options|
        argv.include?("cat-file") ? super("/bin/sh", "-c", script, "sh", printed, said) : super(*argv, **options)
      end
    end.new
  end

  describe "#each_content" do
    describe "of many files" do
      let(:files) { 300.times.to_h { ["skills/s#{it}/SKILL.md", "# Skill #{it}\n"] } }

      before { contents }

      it "reads them all with one git process, asks for each blob once, gives the bytes of each version", :aggregate_failures do
        expect(cat_files.size).to eq(1)
        expect(cat_files.first.last.lines.size).to eq(300)
        expect(contents.to_h { |version, bytes| [version.path, bytes] }).to eq(files)
      end
    end

    describe "of a binary file, and a text file that ends in blank lines" do
      let(:files) { { "image.png" => "\x89PNG\r\n\x1A\n\0\xFF\xFE\n".b, "notes.md" => "a\n\n\n", "empty" => "" } }

      it("gives each byte for byte") { expect(contents.to_h { |version, bytes| [version.path, bytes] }).to eq(files) }
      it("gives binary strings") { expect(contents.map { |_, bytes| bytes.encoding }.uniq).to eq([Encoding::BINARY]) }
    end

    describe "of one blob in several commits" do
      let(:files) { { "a.md" => "same\n" } }

      before do
        write("a.md", "other\n")
        HermeticGit.commit_all(profile, "Change")
        write("a.md", "same\n")
        HermeticGit.commit_all(profile, "Change back")
        contents
      end

      it("lists every version") { expect(versions.size).to eq(3) }
      it("reads each distinct blob once") { expect(cat_files.first.last.lines.size).to eq(2) }
      it("gives what each version holds") { expect(versions.map { |version| contents.to_h.fetch(version) }).to eq(%W[same\n other\n same\n]) }
    end

    describe "of nothing" do
      let(:files) { { "a.md" => "a\n" } }

      it("starts no git") { expect { git.each_content([]) }.not_to change(calls, :size) }
    end

    describe "of an object git does not have" do
      let(:files) { { "a.md" => "a\n" } }
      let(:versions) { [described_class::Version.new(path: "gone.md", commit: "0123456789", blob: "1" * 40)] }

      it { expect { contents }.to raise_error(Dot::Agent::ConfigError, /git could not read the state of your profile: #{"1" * 40} missing/) }
    end

    describe "of a corrupt object" do
      let(:files) { { "a.md" => "a\n" } }
      let(:object) { File.join(profile, ".git/objects", versions.first.blob[0, 2], versions.first.blob[2..]) }

      before do
        File.chmod(0o644, object)
        File.binwrite(object, "XXXX", 0)
      end

      it("tells git's own reason") { expect { contents }.to raise_error(Dot::Agent::ConfigError, /#{versions.first.blob} missing: error: inflate: data stream error/) }
    end
  end

  describe "#each_content when git fails" do
    let(:files) { { "a.md" => "a\n" } }
    let(:runner) { failing_runner(printed, said, "exit 3") }
    let(:printed) { "#{"1" * 40} blob 21\npassword = hunter2xyz\n" }
    let(:said) { "" }
    let(:failure) { "git could not read the state of your profile: " }

    describe "and says why" do
      let(:said) { "fatal: not a git repository\n" }

      it { expect { contents }.to raise_error(Dot::Agent::ConfigError, "#{failure}fatal: not a git repository") }
    end

    describe "without a word on stderr" do
      it("never tells what the files hold") { expect { contents }.to raise_error(Dot::Agent::ConfigError, "#{failure}git exited 3") }
    end

    describe "because it was killed" do
      let(:runner) { failing_runner(printed, said, "kill -KILL $$") }

      it("names the signal, and nothing the files hold") { expect { contents }.to raise_error(Dot::Agent::ConfigError, "#{failure}git was killed by SIGKILL") }
    end

    describe "after bytes that are no UTF-8, on both streams" do
      let(:printed) { "\xFF\xFE password\n" }
      let(:said) { "fatal: \xFF\n" }

      it { expect { contents }.to raise_error(Dot::Agent::ConfigError, "#{failure}fatal: ?") }
    end

    describe "after bytes that are no UTF-8, on stdout only" do
      let(:printed) { "\xFF\xFE password\n" }

      it { expect { contents }.to raise_error(Dot::Agent::ConfigError, "#{failure}git exited 3") }
    end
  end

  describe "#commit" do
    let(:files) { { "a.md" => "a\n" } }

    before { { "user.name" => "Alan Turing", "user.email" => "alan.turing@manchester.edu" }.each { |key, value| HermeticGit.git(profile, "config", key, value) } }

    # git says this on stdout, and it is no file's content.
    it("tells what git printed when there is nothing to commit") { expect { git.commit }.to raise_error(Dot::Agent::ConfigError, /nothing to commit/) }
  end
end
