# frozen_string_literal: true

require "open3"
require "tmpdir"

# The Rakefile in a process of its own, as a person runs it. `build` and
# `release` do too much for a spec, so they are only listed; release_spec.rb runs bin/release.
RSpec.describe "the Rakefile" do # rubocop:disable RSpec/DescribeClass
  let(:root) { Dir.mktmpdir("rakefile") }

  after { FileUtils.remove_entry(root) }

  # @param directory [String]
  # @return [Array(String, Process::Status)] both streams, and the exit status
  def rake(*, directory: File.expand_path("..", __dir__))
    Bundler.with_unbundled_env { Open3.capture2e({ "BUNDLE_GEMFILE" => File.expand_path("../Gemfile", __dir__) }, "bundle", "exec", "rake", *, chdir: directory) }
  end

  # @return [Hash{String => Array<String>}] what each task runs first
  def tasks = rake("--prereqs").first.split(/^rake /).drop(1).to_h { |task| task.split("\n").then { |name, *needs| [name, needs.map(&:strip)] } }

  describe "its tasks" do
    subject(:tasks_and_needs) { tasks }

    it "are the owner's, by name and order, beside Bundler's", :aggregate_failures do
      expect(tasks_and_needs).to include("clean" => [], "permissions" => ["clean"], "build" => ["permissions"], "gem" => ["build"], "default" => ["spec"], "changelog" => [])
      expect(tasks_and_needs.keys).to include("doc", "spec", "install", "install:local", "release")
    end
  end

  it "releases through bin/release alone, and not through Bundler's steps", :aggregate_failures do
    expect(tasks["release"]).to eq([])
    expect(File.read(File.expand_path("../Rakefile", __dir__))).to include(%(task(:release) { Bundler.with_unbundled_env { exec(RbConfig.ruby, "bin/release") } }))
  end

  describe "permissions" do
    let(:modes) { %w[. lib lib/a.rb notes notes/private.json .env.encrypted outside].to_h { [it, File.stat(File.join(root, it)).mode & 0o777] } }

    before do
      FileUtils.cp(File.expand_path("../Rakefile", __dir__), root)
      { "x.gemspec" => %(Gem::Specification.new { |spec| spec.name = "x"; spec.version = "1"; spec.summary = "x" }), "lib/a.rb" => "",
        ".env.encrypted" => "x", "notes/private.json" => "{}", "outside" => "", ".gitignore" => "notes/\noutside\n" }.each do |path, body|
        FileUtils.mkdir_p(File.dirname(File.join(root, path)))
        File.write(File.join(root, path), body)
      end
      File.symlink("outside", File.join(root, "link"))
      HermeticGit.git(root, "init", "-q")
      HermeticGit.commit_all(root)
      %w[lib/a.rb .env.encrypted notes/private.json outside].each { File.chmod(0o600, File.join(root, it)) }
      %w[lib notes .].each { File.chmod(0o700, File.join(root, it)) }
    end

    it "opens what git tracks and the folders on the way, and nothing private", :aggregate_failures do
      expect(rake("permissions", directory: root).last).to be_success
      expect(modes).to eq("." => 0o755, "lib" => 0o755, "lib/a.rb" => 0o644, "notes" => 0o700, "notes/private.json" => 0o600, ".env.encrypted" => 0o600, "outside" => 0o600)
    end
  end
end
