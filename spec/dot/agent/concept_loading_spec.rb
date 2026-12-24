# frozen_string_literal: true

require "open3"
require "rbconfig"

# The document and drawing libraries are heavy, and only `dota concept` uses
# them. The suite has loaded them by the time an example runs, so a Ruby of its
# own loads the library, builds every command and lists what came with them.
RSpec.describe "loading the CLI" do # rubocop:disable RSpec/DescribeClass
  subject(:loaded) do
    output, status = Open3.capture2(RbConfig.ruby, "-I", File.expand_path("../../../lib", __dir__), "-e", <<~RUBY)
      require "dot/agent"
      Dot::Agent::Launcher.new(%w[concept explain --help], $stdin, File.open(File::NULL, "w"), $stderr, Module.new { def self.exit(*) = nil }).execute!
      puts "loaded the command" if Dot::Agent::CLI::Concept::Explain
      puts $LOADED_FEATURES
    RUBY
    status.success? ? output : raise(output)
  end

  it "gives the whole result", :aggregate_failures do
    expect(loaded).to include("loaded the command")
    expect(loaded).not_to match(/asciidown|asciidoctor|prawn|kramdown|rouge|tty.markdown|merbmaid/)
  end
end
