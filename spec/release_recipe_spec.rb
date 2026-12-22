# frozen_string_literal: true

require "digest"
require "open3"
require "tmpdir"

# A release is `rake release`, which release_spec.rb runs. This one reads the
# justfile, so that no recipe grows a release of its own, and builds the gem.
RSpec.describe "the release recipes" do
  let(:justfile) { File.read(File.expand_path("../justfile", __dir__)) }
  let(:release) { recipe("release") }
  let(:release_check) { recipe("release-check") }
  # What no recipe may run: a gem push, a force push in any spelling, a pushed set of tags, an
  # overwritten or deleted tag, and a deleted or overwritten GitHub release. A push
  # of any kind goes through bin/release, so `git ... push` is out too.
  let(:forbidden) { /--force|\bgem\s+push\b|\bgit\b.*\bpush\b|\bpush\b.*\s(-f|\+\S)|--tags|\btag\b.*\s-\w*[fd]\b|--delete|--mirror|--clobber|release (delete|upload)/ }

  # @param name [String] a recipe
  # @return [String, nil] its header and its body
  def recipe(name)
    justfile[/^#{Regexp.escape(name)}:[^\n]*\n(?:(?:[ \t][^\n]*)?\n)*/]
  end

  describe "the forbidden pattern" do
    ["gem push pkg/x.gem", "git push -f origin main", "git -C . push -f origin main", "git push --force-with-lease", "git push origin +main",
     "git push --tags", "git tag -f v1.0.0", "git tag -a -f v1.0.0 -m x", "git tag -d v1.0.0", "git push origin --delete v1.0.0",
     "gh release delete v1.0.0 -y", "gh release upload v1.0.0 x.gem --clobber"].each do |line|
      context "with #{line}" do
        subject { line }

        it { is_expected.to match(forbidden) }
      end
    end

    context "with the script that tags" do
      subject { "bin/release-tag tag {{ version }}" }

      it { is_expected.not_to match(forbidden) }
    end
  end

  describe "the justfile" do
    # Every line of every recipe that runs something: no comments, no blank lines.
    let(:commands) { justfile.lines.grep_v(/^\s*(#|$)/) }

    it "has no recipe that publishes, forces, overwrites or deletes anything" do
      expect(commands.grep(forbidden)).to be_empty
    end

    it "releases through rake release, and nothing else" do
      expect(release).to eq("release:\n    {{ bundle }} rake release\n")
    end

    it "asks RubyGems first in release-check, then runs CI, the gem build, and both tests of that very file" do
      expect(release_check.lines(chomp: true).drop(1).reject(&:empty?).map(&:strip)).to eq(
        ["bin/release-tag check {{ version }}", "{{ just_executable() }} ci", "bin/build-gem pkg",
         "bin/smoke-gem pkg/dot-agent-{{ version }}.gem", "bin/integration-test pkg/dot-agent-{{ version }}.gem"]
      )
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
