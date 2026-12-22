# frozen_string_literal: true

require "digest"
require "open3"
require "tmpdir"

# The release recipes are the one place a mistake cannot be taken back: a pushed
# tag and a published version are permanent. The guard logic has its own spec
# (release_guard_spec.rb); this one reads the justfile, so that nobody can put
# a force push, a tag overwrite or a deleted release back, and builds the gem
# the way `just release-check` does.
RSpec.describe "the release recipes" do
  let(:justfile) { File.read(File.expand_path("../justfile", __dir__)) }
  let(:release) { recipe("release") }
  let(:release_check) { recipe("release-check") }
  let(:shared_checks) { recipe("_release-checks") }
  # The three recipes without their comments, which may mention what they avoid.
  let(:release_recipes) { [release, release_check, shared_checks].join }
  # What no recipe may run: a force push in any spelling, a pushed set of tags, an
  # overwritten or deleted tag, and a deleted or overwritten GitHub release. A push
  # of any kind goes through bin/release-guard, so `git ... push` is out too.
  let(:forbidden) { /--force|\bgit\b.*\bpush\b|\bpush\b.*\s(-f|\+\S)|--tags|\btag\b.*\s-\w*[fd]\b|--delete|--mirror|--clobber|release (delete|upload)/ }
  # The only way a recipe may mention `gem push`: one quoted @echo, with no command
  # substitution and nothing after it.
  let(:printed_only) { /\A\s*@echo "[^"`$]*"\s*\z/ }

  # @param name [String] a recipe
  # @return [String, nil] its header and its body
  def recipe(name)
    justfile[/^#{Regexp.escape(name)}:[^\n]*\n(?:(?:[ \t][^\n]*)?\n)*/]
  end

  describe "the forbidden pattern" do
    ["git push -f origin main", "git -C . push -f origin main", "git push --force-with-lease", "git push origin +main",
     "git push --tags", "git tag -f v1.0.0", "git tag -a -f v1.0.0 -m x", "git tag -d v1.0.0", "git push origin --delete v1.0.0",
     "gh release delete v1.0.0 -y", "gh release upload v1.0.0 x.gem --clobber"].each do |line|
      context "with #{line}" do
        subject { line }

        it { is_expected.to match(forbidden) }
      end
    end

    context "with the guard's own tag command" do
      subject { "bin/release-guard tag {{ version }}" }

      it { is_expected.not_to match(forbidden) }
    end
  end

  describe "the printed-only pattern" do
    context "with the line the release recipe prints" do
      subject { %(    @echo "  gem push pkg/dot-agent-{{ version }}.gem") }

      it { is_expected.to match(printed_only) }
    end

    ['@echo "x"; gem push pkg/x.gem', '@echo "$(gem push pkg/x.gem)"', '@echo "`gem push pkg/x.gem`"', "gem push pkg/x.gem"].each do |line|
      context "with #{line}" do
        subject { line }

        it { is_expected.not_to match(printed_only) }
      end
    end
  end

  describe "the justfile" do
    # Every line of every recipe that runs something: no comments, no blank lines.
    let(:commands) { justfile.lines.grep_v(/^\s*(#|$)/) }

    it { expect(release).not_to be_nil }
    it { expect(release_check).not_to be_nil }
    it { expect(shared_checks).not_to be_nil }

    it "has no recipe that forces, overwrites or deletes anything published" do
      expect(commands.grep(forbidden)).to be_empty
    end

    it "never hides a failure in the release recipes" do
      expect(release_recipes).not_to match(%r{\|\| true|2>\s*/dev/null|2>&1\s*\)?\s*$})
    end

    it "never runs gem push, only prints it" do
      expect(commands.grep(/gem\s+push/)).to all(match(printed_only))
    end

    it "gives release and release-check exactly one dependency, the shared checks" do
      expect([release, release_check].map { it[/\A[^:\n]+:([^\n#]*)/, 1].split }).to eq([["_release-checks"], ["_release-checks"]])
    end

    it "runs the guard, CI, the gem build, and both tests of that very file as its checks" do
      expect(shared_checks).to match(%r{release-guard check.*\n.*ci\n.*build-gem pkg\n.*smoke-gem pkg/dot-agent-\{\{ version \}\}\.gem\n.*integration-test pkg/dot-agent-\{\{ version \}\}\.gem\n.*release-guard check})
    end

    it "tags only through the guard, then makes the GitHub release through its own script" do
      expect(release.lines.drop(1).grep_v(/@echo/).map(&:strip)).to eq(["bin/release-guard tag {{ version }}", "bin/github-release {{ version }} --repo {{ repo }}"])
    end

    it "leaves release-check with nothing that writes after its dependencies" do
      expect(release_check.lines.drop(1).reject { it.strip.empty? }).to all(match(/^\s*@echo /))
    end
  end

  describe "bin/build-gem" do
    subject(:outcome) { Open3.capture3(RbConfig.ruby, File.expand_path("../bin/build-gem", __dir__), directory) }

    let(:directory) { Dir.mktmpdir("build-gem") }
    let(:artifact) { File.join(directory, "dot-agent-#{Dot::Agent::VERSION}.gem") }

    after { FileUtils.remove_entry(directory) }

    it { expect(outcome.last).to be_success }
    it { expect(outcome.first.strip).to eq(artifact) }
    it { expect(outcome[1]).to include("sha256   #{Digest::SHA256.file(outcome.first.strip).hexdigest}") }
    it { expect(outcome[1]).to match(/files    \d+: .*exe 2, lib \d+, resources \d+/) }
    it { expect(outcome[1]).to include("executables  dota, pr-review-labels") }
  end
end
