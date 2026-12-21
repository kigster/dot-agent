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
    it { expect(release).not_to be_nil }
    it { expect(release_check).not_to be_nil }
    it { expect(shared_checks).not_to be_nil }

    it "never forces, overwrites or deletes" do
      expect(release_recipes).not_to match(/--force|\bgit push\b|--tags|tag\s+-f|release delete|\|\| true/)
    end

    it "never runs gem push, only prints it" do
      expect(release_recipes.lines.grep(/gem push/)).to all(match(/^\s*@echo /))
    end

    it "checks before it tags, in release and in release-check" do
      expect([release, release_check]).to all(match(/\A[^\n]*:\s*_release-checks/))
    end

    it "runs the guard, CI, the gem build and its smoke test as its checks" do
      expect(shared_checks).to match(/release-guard check.*\n.*ci\n.*build-gem.*\n.*smoke-gem\n.*release-guard check/)
    end

    it "tags only through the guard" do
      expect(release.lines.grep(/\btag\b/).grep_v(/@echo|release view|release create|Tagged|tag is pushed/)).to eq(["    bin/release-guard tag {{ version }}\n"])
    end

    it "creates a GitHub release only when none exists" do
      expect(release).to match(/if gh release view .*then.*else.*gh release create .* --verify-tag/m)
    end

    it "leaves release-check with nothing that writes" do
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
