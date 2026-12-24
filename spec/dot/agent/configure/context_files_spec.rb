# frozen_string_literal: true

require "fileutils"
require "stringio"
require "tmpdir"
require "tty-prompt"

# The context step of `configure`, on a real profile repository. The editor
# is a lambda that writes what a person would save, so each example says
# exactly what was saved and in which file.
RSpec.describe Dot::Agent::Configure::ContextFiles do
  subject(:run) { step.call(context:, yes:, dry_run:, with: "vim") }

  let(:step) { described_class.new(paths:, reporter: Dot::Agent::Reporter.new(err: stderr, color: false), prompt:, editor:, clock:) }
  let(:root) { File.realpath(Dir.mktmpdir("context-")) }
  let(:paths) { Dot::Agent::Paths.default(env: { "XDG_CONFIG_HOME" => File.join(root, "xdg") }, home: root) }
  let(:profile) { paths.profile }
  let(:stderr) { StringIO.new }
  let(:prompt) { instance_double(TTY::Prompt, yes?: true) }
  let(:context) { nil }
  let(:yes) { false }
  let(:dry_run) { false }
  let(:names) { %w[about-me.md forbidden-identities.md how-i-like-to-work.md] }
  # What the person saves in each file; a file that is not here is closed as it was.
  let(:saves) { { "about-me.md" => "I write Ruby.\n" } }
  let(:opened) { [] }
  let(:editor) do
    lambda do |file, with:|
      opened << [File.basename(file), File.read(file), with]
      File.write(file, saves[File.basename(file)]) if saves.key?(File.basename(file))
    end
  end
  let(:prepare) { nil }
  # A person takes a while over each file.
  let(:clock) { ticking(30) }

  # @param seconds [Numeric]
  # @return [Proc] a clock that is that much later each time it is read
  def ticking(seconds) = [0].then { |now| -> { now[0] += seconds } }

  # @param name [String]
  # @return [String] the profile's context file of that name
  def context_file(name) = File.join(profile, "context", name)

  # @param name [String]
  # @return [String] the gem's template
  def template(name) = File.read(File.join(paths.profile_template, "context", name))

  # @return [Array<String>] the paths of the last commit
  def committed = HermeticGit.git(profile, "show", "--name-only", "--format=", "HEAD").lines(chomp: true)

  # @return [Integer]
  def commits = HermeticGit.git(profile, "rev-list", "--count", "HEAD").to_i

  # @return [Array<String>] what is not committed
  def status = HermeticGit.git(profile, "status", "--porcelain", "--untracked-files=all").lines(chomp: true)

  before do
    FileUtils.mkdir_p(File.join(profile, "config"))
    HermeticGit.git(profile, "init", "--quiet")
    HermeticGit::ENVIRONMENT.slice("GIT_AUTHOR_NAME", "GIT_AUTHOR_EMAIL").values.zip(%w[user.name user.email]) { |value, key| HermeticGit.git(profile, "config", key, value) }
    File.write(File.join(profile, "README.md"), "mine\n")
    HermeticGit.commit_all(profile)
    prepare
  end

  after { FileUtils.remove_entry(root) }

  describe "in a profile without the files" do
    before { run }

    it "opens each template in turn, commits what was written, takes back the templates nobody wrote in", :aggregate_failures do
      expect(opened).to eq(names.map { [it, template(it), "vim"] })
      expect(committed).to eq(["context/about-me.md"])
      expect(HermeticGit.git(profile, "log", "-1", "--format=%s").strip).to eq("Write my agent context")
      expect(Dir.children(File.join(profile, "context"))).to eq(["about-me.md"])
      # leaves nothing for a later commit to sweep up
      expect(status).to be_empty
      expect(stderr.string).to include("context/how-i-like-to-work.md: unchanged, so it is not committed")
    end
  end

  describe "with other work in the profile, staged and not" do
    let(:prepare) do
      File.write(File.join(profile, "config", "configuration.yml"), "sources: []\n")
      File.write(File.join(profile, "README.md"), "edited\n")
      File.write(File.join(profile, "staged.md"), "staged\n")
      HermeticGit.git(profile, "add", "staged.md")
    end

    before { run }

    it("commits the context file alone") { expect(committed).to eq(["context/about-me.md"]) }
    it("leaves the rest as it was") { expect(status).to contain_exactly(" M README.md", "A  staged.md", "?? config/configuration.yml") }
  end

  describe "with a file the person already wrote" do
    let(:prepare) do
      FileUtils.mkdir_p(File.join(profile, "context"))
      File.write(context_file("about-me.md"), "I write Python.\n")
      HermeticGit.commit_all(profile)
    end

    before { run }

    it("opens theirs, not the template") { expect(opened.first).to eq(["about-me.md", "I write Python.\n", "vim"]) }
    it { expect(committed).to eq(["context/about-me.md"]) }

    describe "closed without a change" do
      let(:saves) { {} }

      it { expect(File.read(context_file("about-me.md"))).to eq("I write Python.\n") }
      it { expect(commits).to eq(2) }
    end
  end

  describe "with an edit the person had not committed, closed without a change" do
    let(:saves) { {} }
    let(:prepare) do
      FileUtils.mkdir_p(File.join(profile, "context"))
      File.write(context_file("about-me.md"), "half a thought\n")
    end

    before { run }

    it("is not committed behind their back") { expect(commits).to eq(1) }
    it { expect(File.read(context_file("about-me.md"))).to eq("half a thought\n") }
  end

  { "emptied" => " \n\n", "saved with only blank lines added" => :template }.each do |what, text|
    describe "a template #{what}" do
      let(:saves) { { "about-me.md" => text == :template ? "#{template("about-me.md")}\n\n" : text } }

      before { run }

      it { expect(commits).to eq(1) }
      it { expect(File).not_to exist(context_file("about-me.md")) }
      it { expect(stderr.string).to include("context/about-me.md: saved without text of yours, so it is not committed") }
    end
  end

  describe "a file of theirs, emptied" do
    let(:saves) { { "about-me.md" => "" } }
    let(:prepare) do
      FileUtils.mkdir_p(File.join(profile, "context"))
      File.write(context_file("about-me.md"), "old\n")
      HermeticGit.commit_all(profile)
    end

    before { run }

    it("stays as they saved it") { expect(File.read(context_file("about-me.md"))).to eq("") }
    it("is not committed") { expect(commits).to eq(2) }
  end

  describe "with an editor that returns at once" do
    let(:clock) { ticking(0.1) }
    let(:saves) { {} }

    before { run }

    it("leaves the templates for the editor that is still starting") { expect(status).to eq(names.map { "?? context/#{it}" }) }
    it { expect(commits).to eq(1) }
    it { expect(stderr.string).to include("your editor returned at once", "context/about-me.md, context/forbidden-identities.md, context/how-i-like-to-work.md") }
    it("warns that the command takes every file it names") { expect(stderr.string).to include("leave out of that command any file you did not write in") }
    it("says how to commit them later") { expect(stderr.string).to match(%r{git -C \S+ add -- context/about-me\.md .*--only -- context/about-me\.md}) }

    describe "but saved" do
      let(:saves) { names.to_h { [it, "written\n"] } }

      it { expect(committed).to eq(names.map { "context/#{it}" }) }
      it { expect(stderr.string).not_to include("returned at once") }
    end
  end

  describe "a file the editor renamed" do
    let(:editor) { ->(file, with:) { File.rename(file, "#{file}.mine") if file.end_with?("about-me.md") && with } }

    before { run }

    it { expect(File).to exist(context_file("about-me.md.mine")) }
    it { expect(stderr.string).to include("context/about-me.md: deleted or renamed, so it is not committed") }
  end

  describe "a file saved back to what is committed" do
    let(:saves) { { "about-me.md" => "old\n" } }
    let(:prepare) do
      FileUtils.mkdir_p(File.join(profile, "context"))
      File.write(context_file("about-me.md"), "old\n")
      HermeticGit.commit_all(profile)
      File.write(context_file("about-me.md"), "newer\n")
    end

    before { run }

    it { expect(commits).to eq(2) }
    it { expect(stderr.string).to include("context/about-me.md: the same as in your last commit") }
  end

  describe "in a profile whose directory is a link" do
    let(:prepare) do
      File.rename(profile, File.join(root, "checkout"))
      File.symlink(File.join(root, "checkout"), profile)
    end

    before { run }

    it { expect(opened.size).to eq(3) }
    it { expect(committed).to eq(["context/about-me.md"]) }
    it { expect(File.symlink?(profile)).to be(true) }
  end

  { "merge" => %w[merge --no-commit --no-ff other], "cherry-pick" => %w[cherry-pick other] }.each do |what, command|
    describe "during an unfinished #{what}" do
      let(:prepare) do
        HermeticGit.git(profile, "switch", "--quiet", "-c", "other")
        File.write(File.join(profile, "README.md"), "theirs\n")
        HermeticGit.commit_all(profile)
        HermeticGit.git(profile, "switch", "--quiet", "-")
        File.write(File.join(profile, what == "merge" ? "other.md" : "README.md"), "ours\n")
        HermeticGit.commit_all(profile)
        HermeticGit.run(profile, *command)
        HermeticGit.git(profile, "add", "README.md")
      end

      it { expect { run }.to raise_error(Dot::Agent::ConfigError, %r{context files are written, but your profile has an unfinished #{what}; finish it first, then run: git -C \S+ add -- context/about-me\.md}) }

      describe "the index" do
        before { expect { run }.to raise_error(Dot::Agent::ConfigError) } # rubocop:disable RSpec/ExpectInHook

        it("does not take the file into it") { expect(status).to include("?? context/about-me.md") }
      end
    end
  end

  describe "answering no" do
    let(:prompt) { instance_double(TTY::Prompt, yes?: false) }

    before { run }

    it { expect(opened).to be_empty }
    it { expect(Dir).not_to exist(File.join(profile, "context")) }
    it { expect(prompt).to have_received(:yes?).with("Open them one by one in your editor?", default: true) }

    describe "once every file is written" do
      let(:prepare) do
        FileUtils.mkdir_p(File.join(profile, "context"))
        names.each { File.write(context_file(it), "mine\n") }
      end

      it("is the default") { expect(prompt).to have_received(:yes?).with(anything, default: false) }
    end
  end

  describe "cancelling the question" do
    let(:prompt) { instance_double(TTY::Prompt).tap { allow(it).to receive(:yes?).and_raise(TTY::Reader::InputInterrupt) } }

    it { expect { run }.to raise_error(Interrupt) }
  end

  { "-y" => [:yes, true], "--context" => [:context, true] }.each do |flag, (name, value)|
    describe flag do
      let(name) { value }

      before { run }

      it { expect(prompt).not_to have_received(:yes?) }
      it { expect(opened.size).to eq(3) }
    end
  end

  describe "--no-context" do
    let(:context) { false }
    let(:yes) { true }

    before { run }

    it { expect(opened).to be_empty }
    it { expect(stderr.string).to be_empty }
  end

  describe "with nobody at a terminal" do
    let(:prompt) { nil }
    let(:yes) { true }

    before { run }

    it { expect(opened).to be_empty }
    it { expect(stderr.string).to include("nobody at a terminal, so your context files were not opened: context/about-me.md") }
  end

  describe "a dry run" do
    let(:dry_run) { true }

    before { run }

    it { expect(opened).to be_empty }
    it { expect(stderr.string).to include("dry run: would open your context files: context/about-me.md") }
    it { expect(status).to be_empty }
  end

  describe "with an editor that fails on the second file" do
    let(:editor) do
      lambda do |file, with:|
        raise Dot::Agent::Error, "#{with} exited with status 1" unless file.end_with?("about-me.md")

        File.write(file, "I write Ruby.\n")
      end
    end

    before { run }

    it("keeps and commits the first") { expect(committed).to eq(["context/about-me.md"]) }
    it("leaves no template behind") { expect(status).to be_empty }
    it { expect(stderr.string).to include("vim exited with status 1; your configuration is written") }
  end

  describe "with an editor that is interrupted after it saved" do
    let(:editor) do
      lambda do |file, with:|
        File.write(file, "half")
        raise Dot::Agent::Interrupted, "interrupted while #{with} was open"
      end
    end

    it { expect { run }.to raise_error(Dot::Agent::Interrupted) }

    describe "the profile" do
      before { expect { run }.to raise_error(Dot::Agent::Interrupted) } # rubocop:disable RSpec/ExpectInHook

      it("keeps what was saved") { expect(File.read(context_file("about-me.md"))).to eq("half") }
      it("has no new commit") { expect(commits).to eq(1) }
    end
  end

  describe "with a link where a file goes" do
    let(:outside) { File.join(root, "outside.md").tap { File.write(it, "elsewhere\n") } }
    let(:prepare) do
      FileUtils.mkdir_p(File.join(profile, "context"))
      File.symlink(outside, context_file("how-i-like-to-work.md"))
    end
    let(:saves) { names.to_h { [it, "written\n"] } }

    before { run }

    it("does not open it") { expect(opened.map(&:first)).to eq(names.first(2)) }
    it { expect(File.read(outside)).to eq("elsewhere\n") }
    it { expect(stderr.string).to include("not opened: ") }
  end

  describe "with a link where context/ goes" do
    let(:outside) { File.join(root, "outside").tap { FileUtils.mkdir_p(it) } }
    let(:prepare) { File.symlink(outside, File.join(profile, "context")) }

    before { run }

    it { expect(opened).to be_empty }
    it { expect(Dir.children(outside)).to be_empty }
  end

  describe "with a directory where a file goes" do
    let(:prepare) { FileUtils.mkdir_p(context_file("about-me.md")) }

    before { run }

    it { expect(opened.map(&:first)).to eq(names.last(2)) }
    it { expect(stderr.string).to include("not opened: context/about-me.md is not a file") }
  end

  describe "in a profile that is not a git repository" do
    let(:prepare) { FileUtils.rm_rf(File.join(profile, ".git")) }

    before { run }

    it { expect(File.read(context_file("about-me.md"))).to eq("I write Ruby.\n") }
    it { expect(stderr.string).to include("not a git repository, so nothing was committed") }
  end

  describe "in a profile that ignores the file" do
    let(:prepare) { File.write(File.join(profile, ".gitignore"), "context/\n") }

    before { run }

    it { expect(commits).to eq(1) }
    it { expect(File.read(context_file("about-me.md"))).to eq("I write Ruby.\n") }
    it { expect(stderr.string).to include("context/about-me.md: git ignores it, so it is not committed") }
  end

  describe "when a hook refuses the commit" do
    let(:prepare) do
      File.write(File.join(profile, ".git", "hooks", "pre-commit").tap { FileUtils.mkdir_p(File.dirname(it)) }, "#!/bin/sh\necho no thanks >&2\nexit 1\n", perm: 0o755)
    end

    it "names the command that commits this file alone" do
      expect { run }.to raise_error(Dot::Agent::ConfigError, %r{context files are written, but .*no thanks.*add -- context/about-me\.md && git .*--only -- context/about-me\.md}m)
    end
  end
end
