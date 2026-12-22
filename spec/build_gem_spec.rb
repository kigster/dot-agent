# frozen_string_literal: true

require "open3"
require "rubygems/package"
require "tmpdir"
require_relative "../integration/permissions"

load File.expand_path("../bin/build-gem", __dir__) unless defined?(BuildGem)

# `bin/build-gem` in a scratch checkout that only its owner can read, as a
# restrictive umask or an editor leaves it.
RSpec.describe BuildGem do
  subject(:outcome) { Open3.capture3(HermeticGit::ENVIRONMENT, RbConfig.ruby, File.join(checkout, "bin/build-gem"), File.join(root, "pkg"), umask: 0o077) }

  let(:root) { Dir.mktmpdir("build-gem") }
  let(:checkout) { File.join(root, "checkout") }
  let(:artifact) { outcome.first.strip }
  let(:modes) { modes_in(artifact) }
  let(:license) { %(spec.license = "MIT") }
  let(:gemspec) do
    <<~RUBY
      Gem::Specification.new do |spec|
        spec.name = "dot-agent"
        spec.version = "1.0.0"
        spec.summary = "stand-in"
        spec.authors = ["Alan Turing"]
        #{license}
        spec.files = IO.popen(%w[git ls-files -z exe lib], chdir: __dir__) { it.read.split("\\0") }
        spec.bindir = "exe"
        spec.executables = ["dota"]
      end
    RUBY
  end

  before do
    { "dot-agent.gemspec" => gemspec, "exe/dota" => "#!/usr/bin/env ruby\n", "lib/deep/er.rb" => "", "lib/run.sh" => "#!/bin/sh\n",
      "bin/build-gem" => File.read(File.expand_path("../bin/build-gem", __dir__)) }.each do |path, body|
      FileUtils.mkdir_p(File.dirname(File.join(checkout, path)))
      File.write(File.join(checkout, path), body)
      File.chmod(path.match?(/exe|\.sh/) ? 0o755 : 0o644, File.join(checkout, path))
    end
    HermeticGit.git(checkout, "init", "-q")
    HermeticGit.commit_all(checkout)
    Dir.glob("**/*", base: checkout).each { |path| File.join(checkout, path).then { File.chmod(File.directory?(it) ? 0o700 : 0o600, it) } }
  end

  after { FileUtils.remove_entry(root) }

  # @param file [String] a .gem
  # @return [Hash{String => String}] the mode of each packaged file
  def modes_in(file)
    found = {}
    Gem::Package::TarReader.new(StringIO.new(File.binread(file))).seek("data.tar.gz") do |data|
      Zlib::GzipReader.wrap(data) { |tar| Gem::Package::TarReader.new(tar).each { found[it.full_name] = (it.header.mode & 0o777).to_s(8) } }
    end
    found
  end

  # @return [Hash{String => Integer}]
  def checkout_modes = Dir.glob("**/*", base: checkout).to_h { [it, File.stat(File.join(checkout, it)).mode] }

  it { expect(modes).to eq("exe/dota" => "755", "lib/deep/er.rb" => "644", "lib/run.sh" => "755") }
  it("leaves the checkout alone") { expect { outcome }.not_to(change { checkout_modes }) }
  it("prints the path alone on STDOUT") { expect(outcome.first).to eq("#{File.join(root, "pkg", "dot-agent-1.0.0.gem")}\n") }
  it("says nothing of permissions, which are right") { expect(outcome[1]).not_to match(/world-readable|not executable/) }

  describe "a gem RubyGems warns about" do
    let(:license) { "" }

    it("shows the warning") { expect(outcome[1]).to match(/WARNING:.*licenses is empty/m) }
    it { expect(outcome.last).to be_success }
  end

  describe "a tracked file that is gone" do
    before { File.delete(File.join(checkout, "lib/run.sh")) }

    it("stops the build, naming it") { expect([outcome.last.success?, outcome[1]]).to match([false, %r{build-gem: No such file.*lib/run\.sh}]) }
  end

  describe Integration::Permissions do
    subject(:permissions) { described_class.new(artifact: plain, executables: ["lib/run.sh"]) }

    # What `gem build` makes of the same checkout.
    let(:plain) do
      File.join(root, "plain.gem").tap do |file|
        spec = Gem::Specification.load(File.join(checkout, "dot-agent.gemspec"))
        Gem::DefaultUserInteraction.use_ui(Gem::SilentUI.new) { Dir.chdir(checkout) { Gem::Package.build(spec, true, false, file) } }
      end
    end

    it "names every file of a gem built without the copy" do
      expect(permissions.packaged).to contain_exactly("exe/dota is 0600", "lib/deep/er.rb is 0600", "lib/run.sh is 0600")
    end

    it "names every folder and file of an installed gem that others cannot use" do
      expect(permissions.installed(File.join(checkout, "lib"))).to contain_exactly(". is 0700", "deep is 0700", "deep/er.rb is 0600", "run.sh is 0600")
    end

    it("finds nothing wrong with what bin/build-gem makes") { expect(described_class.new(artifact:, executables: ["lib/run.sh"]).packaged).to eq([]) }
  end
end
