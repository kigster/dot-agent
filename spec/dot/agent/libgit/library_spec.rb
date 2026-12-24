# frozen_string_literal: true

require "fileutils"
require "tmpdir"

# With a gem of its own instead of rugged: the suite runs under Bundler, which
# does not know it, as it would not know rugged in somebody else's project.
RSpec.describe Dot::Agent::Libgit::Library do
  subject(:library) { described_class.new("~> 1.9", name:, path: [root]) }

  let(:root) { Dir.mktmpdir("libgit-library") }
  let(:name) { "stand_in_for_rugged" }

  after do
    $LOAD_PATH.reject! { it.start_with?(root) }
    $LOADED_FEATURES.reject! { it.include?(name) }
    FileUtils.rm_rf(root)
  end

  # Puts a gem where RubyGems would.
  #
  # @param version [String]
  # @param extension [String] a line of its specification
  # @return [void]
  def put(version, extension = "")
    lib = File.join(root, "gems/#{name}-#{version}/lib")
    FileUtils.mkdir_p([lib, File.join(root, "specifications")])
    File.write(File.join(lib, "#{name}.rb"), "$stand_in = #{version.inspect}\n")
    File.write(File.join(root, "specifications/#{name}-#{version}.gemspec"),
               "Gem::Specification.new do |s|\n  s.name = #{name.inspect}\n  s.version = #{version.inspect}\n  s.summary = s.author = 'x'\n  #{extension}\nend\n")
  end

  it "loads the newest that will do, which Bundler does not know", :aggregate_failures do
    %w[1.9.2 1.10.0 2.0.0].each { put(it) }
    expect(library.load).to be(true)
    expect($stand_in).to eq("1.10.0") # rubocop:disable Style/GlobalVars
  end

  it("says no when there is none") { expect(library.load).to be(false) }

  it "says no to one whose extension was never built" do
    put("1.9.2", "s.extensions = ['ext/extconf.rb']")
    expect(library.load).to be(false)
  end
end
