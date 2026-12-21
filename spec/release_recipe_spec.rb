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

  # @param name [String] a recipe
  # @return [String, nil] its header and its body
  def recipe(name)
    justfile[/^#{Regexp.escape(name)}:[^\n]*\n(?:(?:[ \t][^\n]*)?\n)*/]
  end

  describe "the justfile" do
    # Every recipe line that runs something: no comments, no blank lines.
    let(:commands) { justfile.lines.grep_v(/^\s*(#|$)/) }

    it { expect(release).not_to be_nil }
    it { expect(release_check).not_to be_nil }
    it { expect(shared_checks).not_to be_nil }

    it "has no recipe that forces, overwrites or deletes anything published" do
      expect(commands.grep(/--force|\bgit push\b|--tags|\btag\s+-[fd]\b|--delete|--mirror|--clobber|release (delete|upload)/)).to be_empty
    end

    it "never hides a failure in the release recipes" do
      expect(release_recipes).not_to match(%r{\|\| true|2>\s*/dev/null|2>&1\s*\)?\s*$})
    end

    it "never runs gem push, only prints it" do
      expect(commands.grep(/gem push/)).to all(match(/^\s*@echo /))
    end

    it "gives release and release-check exactly one dependency, the shared checks" do
      expect([release, release_check].map { it[/\A[^:\n]+:([^\n#]*)/, 1].split }).to eq([["_release-checks"], ["_release-checks"]])
    end

    it "runs the guard, CI, the gem build and the smoke test of that very file as its checks" do
      expect(shared_checks).to match(%r{release-guard check.*\n.*ci\n.*build-gem pkg\n.*smoke-gem pkg/dot-agent-\{\{ version \}\}\.gem\n.*release-guard check})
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
