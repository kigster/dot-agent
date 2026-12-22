# frozen_string_literal: true

require "stringio"
require "tmpdir"

load File.expand_path("../bin/github-release", __dir__) unless defined?(GithubRelease)

# `bin/github-release` must tell "there is no such release" from "I cannot tell",
# and must never touch a release that exists. A fake `gh` first on PATH stands
# in for GitHub: it logs every call and answers from switches in its state
# directory. Nothing reaches the network.
RSpec.describe GithubRelease do
  let(:root) { Dir.mktmpdir("github-release") }
  let(:bin) { File.join(root, "bin") }
  let(:stderr) { StringIO.new }
  let(:environment) { { "PATH" => "#{bin}:#{ENV.fetch("PATH")}" } }
  let(:argv) { ["1.0.0", "--repo", "https://github.com/example/dot-agent"] }
  let(:calls) { File.exist?(File.join(root, "calls.log")) ? File.readlines(File.join(root, "calls.log"), chomp: true) : [] }

  # `release view` answers by the file named after the situation; `release create` fails when `create-fails` exists.
  let(:fake_gh) do
    <<~SH
      #!/bin/sh
      echo "$@" >> '#{root}/calls.log'
      case "$1 $2" in
        "release view")
          [ -f '#{root}/draft' ] && { echo true; exit 0; }
          [ -f '#{root}/exists' ] && { echo false; exit 0; }
          [ -f '#{root}/broken' ] && { echo "HTTP 401: Bad credentials" >&2; exit 1; }
          echo "release not found" >&2; exit 1 ;;
        "release edit")
          [ -f '#{root}/edit-fails' ] && { echo "HTTP 502" >&2; exit 1; }
          exit 0 ;;
        "release create")
          [ -f '#{root}/create-fails' ] && { echo "HTTP 502" >&2; exit 1; }
          exit 0 ;;
      esac
      exit 3
    SH
  end

  before do
    FileUtils.mkdir_p(bin)
    File.write(File.join(bin, "gh"), fake_gh)
    File.chmod(0o755, File.join(bin, "gh"))
  end

  after { FileUtils.remove_entry(root) }

  describe "CLI" do
    subject(:status) { described_class::CLI.new(argv, stderr:, environment:).call }

    context "when the release is not there" do
      it { is_expected.to eq(0) }

      it "creates it from the verified tag with generated notes" do
        status
        expect(calls).to eq(["release view v1.0.0 --json isDraft --jq .isDraft --repo https://github.com/example/dot-agent",
                             "release create v1.0.0 --verify-tag --generate-notes --repo https://github.com/example/dot-agent"])
      end
    end

    context "when the release exists" do
      before { FileUtils.touch(File.join(root, "exists")) }

      it { is_expected.to eq(0) }

      it "only looks" do
        status
        expect(calls.map { it.split.first(2).join(" ") }).to eq(["release view"])
      end
    end

    context "when the release is a draft, as one whose tag was deleted" do
      before { FileUtils.touch(File.join(root, "draft")) }

      it { is_expected.to eq(0) }

      it "publishes it from the tag" do
        status
        expect(calls.last).to eq("release edit v1.0.0 --draft=false --verify-tag --repo https://github.com/example/dot-agent")
      end

      it "fails when GitHub refuses" do
        FileUtils.touch(File.join(root, "edit-fails"))
        expect([status, stderr.string]).to match([1, /the draft v1\.0\.0 was not published: HTTP 502/])
      end
    end

    context "when gh fails for another reason" do
      before { FileUtils.touch(File.join(root, "broken")) }

      it { is_expected.to eq(1) }

      it "creates nothing and says it cannot tell" do
        status
        expect([calls.size, stderr.string]).to match([1, include("cannot tell whether the release v1.0.0 exists", "Bad credentials")])
      end
    end

    context "when creating fails" do
      before { FileUtils.touch(File.join(root, "create-fails")) }

      it { is_expected.to eq(1) }

      it "prints how to finish by hand, with the repository" do
        status
        expect(stderr.string).to include("gh release create v1.0.0 --verify-tag --generate-notes --repo https://github.com/example/dot-agent")
      end
    end

    context "without --repo" do
      let(:argv) { ["1.0.0"] }

      it { is_expected.to eq(64) }
    end

    context "without a version" do
      let(:argv) { ["--repo", "x"] }

      it { is_expected.to eq(64) }
    end

    context "with an unknown option" do
      let(:argv) { ["1.0.0", "--delete"] }

      it { is_expected.to eq(64) }
    end
  end
end
