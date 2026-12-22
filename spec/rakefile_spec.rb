# frozen_string_literal: true

require "open3"
require "tmpdir"

# The Rakefile in a process of its own, as a person runs it. `clean`,
# `permissions` and `build` change the checkout, so they are only listed.
RSpec.describe "the Rakefile" do # rubocop:disable RSpec/DescribeClass
  let(:root) { Dir.mktmpdir("rakefile") }
  let(:generator) { %(echo "arguments: $*"; [ "$CHANGELOG_GITHUB_TOKEN" = "sesame" ] && echo "it has the token") }
  let(:environment) { { "PATH" => "#{root}:#{ENV.fetch("PATH")}", "CHANGELOG_GITHUB_TOKEN" => nil } }

  before { { "github_changelog_generator" => generator, "gh" => "echo sesame" }.each { |name, body| stub_program(name, body) } }

  after { FileUtils.remove_entry(root) }

  # @param name [String]
  # @param body [String] shell
  # @return [void]
  def stub_program(name, body)
    File.write(File.join(root, name), "#!/bin/sh\n#{body}\n")
    File.chmod(0o755, File.join(root, name))
  end

  # @return [Array(String, Process::Status)] both streams, and the exit status
  def rake(*) = Bundler.with_unbundled_env { Open3.capture2e(environment, "bundle", "exec", "rake", *, chdir: File.expand_path("..", __dir__)) }

  describe "its tasks" do
    subject(:tasks) { rake("--prereqs").first.split(/^rake /).drop(1).to_h { |task| task.split("\n").then { |name, *needs| [name, needs.map(&:strip)] } } }

    it "are the owner's, by name and order, beside Bundler's", :aggregate_failures do
      expect(tasks).to include("clean" => [], "permissions" => ["clean"], "build" => ["permissions"], "gem" => ["build"], "default" => ["spec"], "changelog" => [])
      expect(tasks.keys).to include("doc", "spec", "install", "install:local", "release")
    end
  end

  describe "changelog" do
    subject(:outcome) { rake("changelog").then { |output, status| [output, status.exitstatus] } }

    it "names this version as the next release" do
      expect(outcome).to match([include("arguments: --user kigster --project dot-agent --future-release v#{Dot::Agent::VERSION}\n"), 0])
    end

    it "hands over gh's token without printing it", :aggregate_failures do
      expect(outcome.first).to include("it has the token")
      expect(outcome.first).not_to include("sesame")
    end

    describe "without the generator" do
      let(:generator) { "exit 127" }

      it { expect(outcome).to match([include("run: gem install github_changelog_generator"), 1]) }
    end

    describe "when the generator fails" do
      let(:generator) { "exit 3" }

      it { expect(outcome).to match([include("failed: github_changelog_generator"), 1]) }
    end
  end
end
