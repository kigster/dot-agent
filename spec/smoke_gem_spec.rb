# frozen_string_literal: true

require "rubygems/package"
require "stringio"
require "tmpdir"

load File.expand_path("../bin/smoke-gem", __dir__) unless defined?(SmokeGem)

# `bin/smoke-gem` installs the gem into a scratch GEM_HOME but keeps the real gem
# directories on GEM_PATH for the dependencies. A higher dot-agent installed
# there would be the one `dota` loads, so the smoke test would test it instead.
# These examples install a tiny stand-in dot-agent 1.0.0 (two empty
# executables, no dependencies) and put a 9.9.9 in a directory that plays the real gems.
RSpec.describe SmokeGem do
  subject(:smoke) { described_class.new(room: Integration::CleanRoom.new(scratch:, gem_file:, out:, gem_path: [elsewhere])) }

  let(:root) { Dir.mktmpdir("smoke-gem") }
  let(:scratch) { File.join(root, "scratch") }
  let(:elsewhere) { File.join(root, "elsewhere") }
  let(:out) { StringIO.new }
  let(:gem_file) do
    File.join(root, "dot-agent-1.0.0.gem").tap { |file| Dir.chdir(root) { Gem::Package.build(stand_in("1.0.0"), true, false, file) } }
  end

  # @param version [String]
  # @return [Gem::Specification] a dot-agent whose executables are empty
  def stand_in(version)
    Gem::Specification.new do |spec|
      spec.name = "dot-agent"
      spec.version = version
      spec.summary = "stand-in"
      spec.authors = ["Alan Turing"]
      spec.bindir = "exe"
      spec.executables = Integration::CleanRoom::COMMANDS
      spec.files = spec.executables.map { "exe/#{it}" }
    end
  end

  before do
    FileUtils.mkdir_p(File.join(root, "exe"))
    Integration::CleanRoom::COMMANDS.each { File.write(File.join(root, "exe", it), "") }
    FileUtils.mkdir_p([File.join(elsewhere, "specifications"), File.join(elsewhere, "gems")])
  end

  after { FileUtils.remove_entry(root) }

  context "with a higher dot-agent in the real gem directories" do
    before do
      File.write(File.join(elsewhere, "specifications", "dot-agent-9.9.9.gemspec"), stand_in("9.9.9").to_ruby)
      FileUtils.mkdir_p(File.join(elsewhere, "gems", "dot-agent-9.9.9"))
    end

    it "fails, naming the version that shadows the scratch install and where it is" do
      expect { smoke.call }.to raise_error(described_class::Failure, /dot-agent 9\.9\.9 in #{Regexp.escape(File.realpath(elsewhere))} shadows the scratch install of 1\.0\.0/)
    end
  end

  context "with nothing to shadow it" do
    it "says dota loads the scratch install, then goes on to the contents" do
      expect { smoke.call }.to raise_error(described_class::Failure, %r{resources/ holds bin})
      expect(out.string).to include("ok  dota loads dot-agent 1.0.0 from the scratch install")
    end
  end
end
