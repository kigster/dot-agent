# frozen_string_literal: true

# A spec that runs git on its own reads the developer's global configuration:
# `commit.gpgsign` signs a throwaway commit with the real key, `core.hooksPath`
# runs the developer's hooks, and a failed seed passes unnoticed. Every spec
# goes through `HermeticGit` instead, and this one reads the sources to make
# sure none stopped doing so.
RSpec.describe HermeticGit do
  # git as a command a Ruby process runs: through Open3, system, spawn, popen
  # or exec. Fake `git` scripts a spec writes for dota to run are strings, not
  # calls, and do not match. `git ls-files` only reads the repository under
  # test, as the gemspec does, so it is the one exception.
  let(:invocation) { /(?:Open3\.\w+|\bsystem|\bspawn|IO\.popen|\bexec)\b(?!.*ls-files)[^\n]*(?:"git"|'git'|%w\[git\b)/ }
  let(:sources) do
    Dir.glob(File.join(__dir__, "**", "*.rb")).reject { it.end_with?("support/hermetic_git.rb", "hermetic_git_spec.rb") }
  end

  describe "the specs" do
    subject(:offences) do
      sources.flat_map do |file|
        File.readlines(file).each_with_index.filter_map do |line, number|
          "#{file.delete_prefix("#{__dir__}/")}:#{number + 1}: #{line.strip}" if line.match?(invocation) && !line.lstrip.start_with?("#")
        end
      end
    end

    it("run git only through HermeticGit") { is_expected.to be_empty }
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
