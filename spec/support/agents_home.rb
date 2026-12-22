# frozen_string_literal: true

require "fileutils"
require "stringio"

# A throwaway home with a valid profile, laid out like the home of somebody
# who used coding agents before dota: `skill`, `bundle`, `file` and `link` put
# things in it, each at a path below the home.
RSpec.shared_context "with an agents home" do
  let(:root) { File.realpath(Dir.mktmpdir("agents-home")) }
  let(:home) { File.join(root, "home") }
  let(:paths) do
    Dot::Agent::Paths.new(resources: Dot::Agent::Paths.default(env: {}).resources, work: at(".local/share/dot-agent"),
                          agents: at(".agents"), claude: at(".claude"), home:)
  end
  let(:profile) { paths.profile }
  let(:configuration) { "agents:\n  - name: claude\n  - name: codex\nsources: []\n" }
  let(:err) { StringIO.new }
  let(:output) { err.string }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }

  before do
    file(".config/dot-agent/profile/.dot-agent.yml", "schema_version: 1\ntype: personal-profile\n")
    file(".config/dot-agent/profile/config/configuration.yml", configuration)
  end

  after { FileUtils.rm_rf(root) }

  # @param relative [String]
  # @return [String] the path below the home
  def at(relative) = File.expand_path(relative, home)

  # @param relative [String]
  # @param body [String]
  # @param time [Time, nil] its modification time
  # @return [String] the absolute path
  def file(relative, body = "", time: nil)
    at(relative).tap do |path|
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, body)
      File.utime(time, time, path) if time
    end
  end

  # @param relative [String] the skill's folder
  # @param body [String] below the frontmatter
  # @param time [Time, nil]
  # @param front [Hash{Symbol => Object}] more frontmatter
  # @return [String] the absolute path of the folder
  def skill(relative, body = "Do it.", time: nil, **front)
    lines = { name: File.basename(relative), **front }.map { |key, value| "#{key}: #{value.is_a?(Hash) ? JSON.generate(value) : value}\n" }
    File.dirname(file(File.join(relative, "SKILL.md"), "---\n#{lines.join}---\n\n#{body}\n", time:))
  end

  # @param relative [String] the plugin's folder
  # @param manifest [Hash]
  # @return [String] the absolute path of the folder
  def bundle(relative, **manifest)
    file(File.join(relative, ".claude-plugin/plugin.json"), JSON.generate({ name: File.basename(relative), **manifest }))
    at(relative)
  end

  # @param relative [String]
  # @param target [String] as the link holds it, or a path below the home
  # @return [String] the absolute path of the link
  def link(relative, target)
    FileUtils.mkdir_p(File.dirname(at(relative)))
    at(relative).tap { File.symlink(target, it) }
  end

  # What dota itself would have installed: real copies in ~/.agents, links, and the record of both.
  #
  # @param names [Array<String>] skills
  # @return [void]
  def install_with_dota(*names)
    quiet = Dot::Agent::Reporter.new(err: StringIO.new, color: false)
    names.each { file(".local/share/dot-agent/skills/#{it}/SKILL.md", "---\nname: #{it}\n---\n\ndota's\n") }
    Dot::Agent::Copier.new(paths:, reporter: quiet).call
    Dot::Agent::Linker.new(paths:, reporter: quiet).call
  end

  # @param directory [String]
  # @return [Hash{String => String}] every file and link below it, with its content or target
  def snapshot(directory = home)
    Dir.glob("**/*", File::FNM_DOTMATCH, base: directory).sort.each_with_object({}) do |name, found|
      path = File.join(directory, name)
      found[name] = File.symlink?(path) ? "-> #{File.readlink(path)}" : File.binread(path) if File.symlink?(path) || File.file?(path)
    end
  end
end
