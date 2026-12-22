# frozen_string_literal: true

require "open3"
require "rubygems/package"
require "tmpdir"

# `bin/release` in a scratch checkout with a bare origin. No real `gem`, `gh`
# or generator can be reached: the environment is built from nothing, PATH
# starts with the stand-ins and holds no directory of rbenv, HOME has no
# credentials, and RUBYGEMS_HOST is a server of this spec.
RSpec.describe "bin/release" do # rubocop:disable RSpec/DescribeClass
  subject(:outcome) { release }

  let(:root) { File.realpath(Dir.mktmpdir("release")) }
  let(:origin) { File.join(root, "origin.git") }
  let(:work) { File.join(root, "work") }
  let(:stubs) { File.join(root, "stubs") }
  let(:rubygems) { FakeRubyGems.new(answer) }
  let(:answer) { "404 Not Found" }
  let(:generator) { %(while [ "$1" != --output ]; do shift; done; printf '# Changelog\\n\\n## [v1.0.0](x) (2026-12-22)\\n\\n- One\\n' > "$2") }
  let(:push) { %(cp "$2" '#{root}/pushed.gem') }
  let(:calls) { File.exist?(File.join(root, "calls")) ? File.readlines(File.join(root, "calls"), chomp: true) : [] }
  let(:environment) do
    HermeticGit::ENVIRONMENT.merge("PATH" => [stubs, File.dirname(HermeticGit::GIT), "/usr/bin", "/bin"].join(":"), "HOME" => root,
                                   "RUBYGEMS_HOST" => rubygems.url, "LANG" => "en_US.UTF-8")
  end
  let(:gemspec) do
    <<~RUBY
      Gem::Specification.new do |spec|
        spec.name = "dot-agent"
        spec.version = "1.0.0"
        spec.summary = "stand-in"
        spec.authors = ["Alan Turing"]
        spec.files = %w[CHANGELOG.md lib/dot/agent/version.rb]
      end
    RUBY
  end

  before do
    gh = %([ "$1" = auth ] && echo sesame; [ "$2" = view ] && { echo "release not found"; exit 1; }; exit 0)
    { "gem" => push, "gh" => gh, "github_changelog_generator" => generator }.each { |name, body| stand_in(name, body) }
    { "dot-agent.gemspec" => gemspec, "CHANGELOG.md" => "old\n", ".gitignore" => "pkg/\n",
      "lib/dot/agent/version.rb" => "module Dot; module Agent; VERSION = '1.0.0'; end; end\n" }.each { |path, body| write(path, body) }
    %w[release release-tag changelog build-gem github-release].each { write("bin/#{it}", File.read(File.expand_path("../bin/#{it}", __dir__))) }
    HermeticGit.git(root, "init", "-q", "--bare", "-b", "main", origin)
    HermeticGit.git(root, "init", "-q", "-b", "main", work)
    HermeticGit.git(work, "remote", "add", "origin", origin)
    HermeticGit.commit_all(work, "Version 1.0.0")
    HermeticGit.git(work, "tag", "v1.0.0")
    HermeticGit.git(work, "push", "-q", "origin", "main", "v1.0.0")
  end

  after do
    rubygems.close
    FileUtils.remove_entry(root)
  end

  # @param path [String] in the checkout
  # @param body [String]
  # @return [void]
  def write(path, body)
    FileUtils.mkdir_p(File.dirname(File.join(work, path)))
    File.write(File.join(work, path), body)
  end

  # @param name [String]
  # @param body [String] shell
  # @return [void]
  def stand_in(name, body)
    FileUtils.mkdir_p(stubs)
    File.write(File.join(stubs, name), "#!/bin/sh\necho \"#{name} $*\" >> '#{root}/calls'\n#{body}\n")
    File.chmod(0o755, File.join(stubs, name))
  end

  # Refuses to run unless each command is found among the stand-ins.
  #
  # @return [Array(String, Integer)] everything printed, and the exit status
  def release
    %w[gem gh github_changelog_generator].each do |name|
      found = environment["PATH"].split(":").map { File.join(it, name) }.find { File.executable?(it) }
      raise "#{name} would be #{found.inspect}" unless found == File.join(stubs, name)
    end
    output, status = Open3.capture2e(environment, RbConfig.ruby, File.join(work, "bin/release"), unsetenv_others: true, chdir: work)
    [output, status.exitstatus]
  end

  # @param dir [String]
  # @param name [String]
  # @return [String] the commit
  def commit(dir, name) = HermeticGit.git(dir, "rev-parse", "#{name}^{commit}").strip

  # @return [Array<String>] the subject of each commit on origin's main, newest first
  def subjects = HermeticGit.git(origin, "log", "--format=%s", "main").lines(chomp: true)

  # @return [Array<String>] where the released thing is, everywhere
  def places = [commit(work, "HEAD"), commit(work, "v1.0.0"), commit(origin, "main"), commit(origin, "v1.0.0")]

  # @return [String] the changelog in the gem that was pushed
  def shipped
    Dir.mktmpdir do |directory|
      Gem::Package.new(File.join(root, "pushed.gem")).extract_files(directory)
      File.read(File.join(directory, "CHANGELOG.md"))
    end
  end

  it "tags, pushes and publishes the commit that holds the new changelog", :aggregate_failures do
    expect(outcome.last).to eq(0), outcome.first
    expect(subjects).to eq(["Update CHANGELOG for 1.0.0", "Version 1.0.0"])
    expect(places.uniq.size).to eq(1)
    expect(shipped).to start_with("# Changelog\n\n## [v1.0.0]")
  end

  it "publishes last, once, through the stand-ins", :aggregate_failures do
    expect(outcome.first).not_to include("sesame")
    expect(calls.map { it.split.first(3).join(" ") }).to eq(["gh auth token", "github_changelog_generator --user kigster", "gh release view",
                                                             "gh release create", "gem push pkg/dot-agent-1.0.0.gem"])
    expect(calls[1]).to include("--future-release v1.0.0 --exclude-tags v1.0.0 --output ")
  end

  it "commits the changelog alone, and says that other changes are not committed", :aggregate_failures do
    write("notes.txt", "mine\n")
    HermeticGit.git(work, "add", "notes.txt")
    expect(outcome.first).to include("warning: uncommitted changes would ship")
    expect(HermeticGit.git(work, "show", "--format=", "--name-only", "HEAD")).to eq("CHANGELOG.md\n")
    expect(HermeticGit.git(work, "status", "--porcelain")).to eq("A  notes.txt\n")
  end

  it "makes no commit when the changelog is as it was" do
    write("CHANGELOG.md", "# Changelog\n\n## [v1.0.0](x) (2026-12-22)\n\n- One\n")
    HermeticGit.commit_all(work, "By hand")
    outcome
    expect(subjects.first).to eq("By hand")
  end

  describe "a version RubyGems has" do
    let(:answer) { "200 OK" }

    it "stops before anything else", :aggregate_failures do
      expect { outcome }.not_to(change { places })
      expect(outcome).to match([/\Arelease-tag: dot-agent 1\.0\.0 is on RubyGems already[^\n]*\n\z/, 1])
      expect(calls).to eq([])
    end
  end

  {
    "the generator is not installed" => ["exit 127", "run: gem install github_changelog_generator"],
    "the generator cannot reach GitHub" => ["exit 1", "github_changelog_generator failed"],
    "the generator writes nothing" => ["exit 0", "wrote no heading for v1.0.0"]
  }.each do |what, (body, reason)|
    describe "when #{what}" do
      let(:generator) { body }

      it "warns, and releases with the changelog as it is", :aggregate_failures do
        expect(outcome).to match([include(reason, "warning: going on with CHANGELOG.md as it is"), 0])
        expect([subjects, shipped]).to eq([["Version 1.0.0"], "old\n"])
      end
    end
  end

  it "goes on without a GitHub token", :aggregate_failures do
    stand_in("gh", %([ "$1" = auth ] && exit 1; [ "$2" = view ] && { echo "release not found"; exit 1; }; exit 0))
    expect(outcome).to match([include("no GitHub token; run: gh auth login"), 0])
    expect(calls.grep(/generator/)).to eq([])
  end

  describe "a push RubyGems refuses, as after a wrong MFA code" do
    let(:push) { "exit 1" }

    it "says that nothing was published, and the next run finishes", :aggregate_failures do
      expect(outcome).to match([include("release: gem push failed; nothing was published"), 1])
      stand_in("gem", %(cp "$2" '#{root}/pushed.gem'))
      expect(release.last).to eq(0)
      expect([subjects.size, places.uniq.size]).to eq([2, 1])
    end
  end

  describe "when origin's main has moved on" do
    before do
      HermeticGit.git(root, "clone", "-q", origin, "other")
      HermeticGit.commit_all(File.join(root, "other"), "Theirs")
      HermeticGit.git(File.join(root, "other"), "push", "-q", "origin", "main")
    end

    it "publishes nothing, and says so", :aggregate_failures do
      expect(outcome).to match([include("release: git push failed; nothing was published"), 1])
      expect(calls.grep(/^gem /)).to eq([])
    end
  end

  it "never pushes another branch as main", :aggregate_failures do
    HermeticGit.git(work, "checkout", "-q", "-b", "topic")
    expect(outcome).to match([include("warning: this is not main, so only the tag is pushed"), 0])
    expect(subjects).to eq(["Version 1.0.0"])
  end
end
