# frozen_string_literal: true

require_relative "support/git_guard"

# A spec that runs git on its own reads the developer's global configuration:
# `commit.gpgsign` signs a throwaway commit with the real key, `core.hooksPath`
# runs the developer's hooks, and a failed seed passes unnoticed. Every spec
# goes through `HermeticGit` instead, and `GitGuard` reads the sources, as
# syntax trees, to make sure none stopped doing so.
RSpec.describe HermeticGit do
  describe "the specs" do
    subject(:offences) do
      sources = Dir.glob(File.join(__dir__, "**", "*.rb")).to_h { [it.delete_prefix("#{__dir__}/"), File.read(it)] }
      GitGuard.offences(sources, exempt: ["support/hermetic_git.rb"]).map(&:to_s)
    end

    it("run git only through HermeticGit") { is_expected.to be_empty }
  end

  # Each form is a way a spec could run git on its own. Fake `git` scripts a
  # spec writes for dota to run are strings, not calls, and do not appear here.
  describe GitGuard do
    subject(:offences) { described_class.offences({ "spec/example_spec.rb" => source, "spec/support/wrappers.rb" => wrappers }) }

    let(:wrappers) { "def git(dir, *) = HermeticGit.git(dir, *)\ndef git_output(dir, *) = Open3.capture2e(GIT, \"-C\", dir, *)\n" }

    {
      "a single string through Open3" => 'Open3.capture2e("git commit -m x")',
      "a single string through system" => 'system("git tag -s v1")',
      "a command in %x" => "%x{git commit}",
      "a command in backticks" => "`git commit -m x`",
      "a command in backticks with an interpolation" => "`git commit -m \#{message}`",
      "a command split over lines" => %(Open3.capture3(\n  "git",\n  "-C", dir,\n  "commit"\n)),
      "an absolute path" => 'Open3.capture3("/usr/bin/git", "commit")',
      "a path from /opt" => 'system("/opt/homebrew/bin/git", "push")',
      "a call that also mentions ls-files" => 'system("git", "commit", "-m", "ls-files")',
      "a subcommand behind -C" => 'Open3.capture3("git", "-C", dir, "merge", "topic")',
      "spawn" => 'spawn("git", "push")',
      "popen with a word list" => "IO.popen(%w[git commit -m x])",
      "popen with an array" => 'IO.popen(["git", "merge", "topic"])',
      "exec" => 'exec("git", "rebase", "main")',
      "Process.spawn" => 'Process.spawn("git", "config", "user.name", "x")',
      "Kernel.system" => 'Kernel.system("git", "tag", "v1")',
      "an environment hash first" => 'Open3.capture3({ "A" => "1" }, "git", "commit")',
      "an environment variable first" => 'Open3.capture3(env, "git", "commit")',
      "an interpolated command" => "Open3.capture2e(\"git commit -m \#{message}\")",
      "a read-only command that bypasses the helper" => 'Open3.capture2e("git", "log")',
      "a shell script" => 'Open3.capture2e("sh", "-c", "cd x && git commit -m y")',
      "the git constant of another wrapper, writing" => 'Open3.capture2e(ProfileRepository::GIT, "-C", dir, "commit", "-m", "x")',
      "an interpolated git constant, writing" => "Open3.capture2e(\"\#{GIT} -C \#{dir} push\")",
      "a wrapper that does not use HermeticGit" => 'git_output(dir, "push")'
    }.each do |name, source|
      describe name do
        let(:source) { source }

        it { is_expected.not_to be_empty }
      end
    end

    {
      "the helper" => 'HermeticGit.git(dir, "commit", "-m", "x")',
      "the helper's commit" => 'HermeticGit.commit_all(dir, "x")',
      "a local method that delegates to the helper" => 'git(dir, "commit", "-m", "x")',
      "git ls-files, as the gemspec reads it" => "IO.popen(%w[git ls-files -z], err: IO::NULL) { it.read }",
      "git ls-files behind -C" => 'system("git", "-C", dir, "ls-files")',
      "git ls-files in one string" => 'Open3.capture2e("git ls-files")',
      "read-only git through a wrapper constant" => 'Open3.capture2e(ProfileRepository::GIT, "-C", dir, "log")',
      "init through a wrapper constant" => 'system(ProfileRepository::GIT, "init", "--bare", dir, exception: true)',
      "writing git with the hermetic environment" => 'Open3.capture3(ProfileRepository::ENVIRONMENT, ProfileRepository::GIT, "commit")',
      "read-only calls through a wrapper" => 'git_output(dir, "log", "--format=%s")',
      "a shell that does not run git" => 'Open3.capture2("sh", "-c", "command -v git")',
      "a script run through its path" => 'Open3.capture3({ "NO_COLOR" => "1" }, script, *)',
      "a process that is not git" => 'Process.spawn("true")',
      "git mentioned in a string" => %q(File.write(path, "#!/bin/sh\nexec git commit\n")),
      "git mentioned in a comment" => "# system(\"git\", \"commit\")\nnil"
    }.each do |name, source|
      describe name do
        let(:source) { source }

        it { is_expected.to be_empty }
      end
    end

    describe "an offence" do
      subject(:offence) { offences.first }

      let(:source) { "x = 1\n\nsystem(\"git\", \"commit\")\n" }

      its(:line) { is_expected.to eq(3) }
      its(:file) { is_expected.to eq("spec/example_spec.rb") }
      its(:to_s) { is_expected.to eq("spec/example_spec.rb:3: runs git directly, not through HermeticGit: system(\"git\", \"commit\")") }
    end

    describe "the helper's own file" do
      subject(:offences) { described_class.offences({ "spec/support/hermetic_git.rb" => 'system("git", "commit")' }, exempt: ["support/hermetic_git.rb"]) }

      it { is_expected.to be_empty }
    end
  end

  describe ".git" do
    let(:directory) { Dir.mktmpdir("hermetic-git") }
    let(:repository) { File.join(directory, "repository") }
    # A global configuration that would sign every commit with a program that
    # fails, and run hooks from a directory that does not exist.
    let(:signing_configuration) do
      File.join(directory, "signing.gitconfig").tap do |path|
        File.write(path, "[commit]\n\tgpgsign = true\n[gpg]\n\tprogram = /usr/bin/false\n[core]\n\thooksPath = #{directory}/no-hooks\n")
      end
    end

    before do
      FileUtils.mkdir_p(repository)
      described_class.git(repository, "init", "--quiet", "-b", "main")
      File.write(File.join(repository, "file.txt"), "x\n")
    end

    after { FileUtils.remove_entry(directory) }

    it { expect { described_class.git(repository, "no-such-subcommand") }.to raise_error(RuntimeError, /no-such-subcommand failed/) }

    describe "a commit under a global configuration that signs and runs hooks" do
      before { described_class.commit_all(repository, "Seed", env: { "GIT_CONFIG_GLOBAL" => signing_configuration }) }

      it { expect(described_class.git(repository, "log", "--format=%an <%ae> %s")).to eq("Alan Turing <alan.turing@manchester.edu> Seed\n") }
    end
  end
end
