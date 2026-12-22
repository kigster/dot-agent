# frozen_string_literal: true

require "stringio"
require_relative "checkout/profile_repository"

# A removal killed at each rename and each delete it does, as `kill -9` or a
# power cut would, and then run again. Each time a child process does the
# removal and ends itself, so no `ensure` of it runs.
RSpec.describe Dot::Agent::Removal do
  include_context "with a hermetic git"

  let(:base) { File.realpath(root) }
  let(:home) { File.join(base, "home") }
  let(:template) { File.join(base, "template") }
  let(:profile) { paths.profile }
  let(:paths) do
    Dot::Agent::Paths.new(resources: File.join(base, "gem/resources"), work: File.join(home, ".local/share/dot-agent"),
                          agents: File.join(home, ".agents"), claude: File.join(home, ".claude"), home:)
  end
  # What the user made, which every run has to leave.
  let(:own) do
    { ".claude/settings.json" => "{}\n", ".agents/skills/mine/SKILL.md" => "mine\n",
      ".agents/skills/tidy/notes.md" => "added\n", ".agents/context/about.md" => "edited\n" }
  end
  # @return [Array(Array(Integer, String), Hash)] where a run can be stopped, and what a whole one leaves
  let(:whole_run) { [points, contents] }

  before do
    { File.join(paths.resources, "config/AGENTS.md") => "# instructions\n", File.join(paths.resources, "bin/setup-worktree") => "#!/bin/sh\n",
      File.join(paths.skills, "tidy/SKILL.md") => "tidy\n", File.join(profile, ".dot-agent.yml") => "schema_version: 1\ntype: personal-profile\n",
      File.join(profile, "context/about.md") => "# about\n", File.join(profile, "context/more.md") => "# more\n" }.each { |path, body| write(path, body) }
    HermeticGit.git(profile, "init", "--quiet", "--initial-branch", "main")
    HermeticGit.git(base, "init", "--quiet", "--bare", "profile.git")
    HermeticGit.git(profile, "remote", "add", "origin", File.join(base, "profile.git"))
    Dot::Agent::Copier.new(paths:, reporter:).call
    Dot::Agent::Linker.new(paths:, reporter:).call
    HermeticGit.commit_all(profile)
    HermeticGit.git(profile, "push", "--quiet", "-u", "origin", "HEAD")
    own.each { |path, body| write(File.join(home, path), body) }
    FileUtils.cp_r(home, template, preserve: true)
  end

  # @return [Dot::Agent::Reporter]
  def reporter = Dot::Agent::Reporter.new(err: StringIO.new, color: false)

  # @param path [String]
  # @param body [String]
  # @return [void]
  def write(path, body)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end

  # @return [void]
  def start_over
    FileUtils.rm_rf(home)
    FileUtils.cp_r(template, home, preserve: true)
  end

  # Removes everything in a child process, which calls the block before each
  # rename and each delete.
  #
  # @yieldparam number [Integer] from 0
  # @yieldparam path [String]
  # @return [Integer] its exit status
  def remove(&)
    child = fork do
      watch(&)
      described_class.new(paths:, reporter:, prompt: nil).call(yes: true)
      exit!(0)
    rescue StandardError
      exit!(1)
    end
    Process.wait2(child).last.exitstatus
  end

  # Only ever called in the child.
  #
  # @return [void]
  def watch(&before)
    number = -1
    { File => %i[rename delete unlink], Dir => %i[rmdir delete unlink] }.each do |owner, names|
      hook = Module.new do
        names.each { |name| define_method(name) { |*paths| before.call(number += 1, paths.first.to_s) && super(*paths) } }
      end
      owner.singleton_class.prepend(hook)
    end
  end

  # Every one, but for git's own files: of those, the first, the middle and
  # the last of each repository deleted.
  #
  # @return [Array<Array(Integer, String)>] where to stop
  def points
    log = File.join(base, "log")
    remove { |number, path| File.write(log, "#{number}\t#{path}\n", mode: "a") }
    all = File.readlines(log, chomp: true).map { it.split("\t") }.map { |number, path| [number.to_i, path.delete_prefix("#{home}/")] }
    git, others = all.partition { |_, path| path.include?("/.git/") }
    others + git.slice_when { |(before, _), (after, _)| after != before + 1 }.flat_map { [it.first, it[it.size / 2], it.last] }.uniq
  end

  # @return [Array<String>] what is not as the user left it
  def lost = own.reject { |path, body| File.file?(File.join(home, path)) && File.read(File.join(home, path)) == body }.keys

  # @return [Hash{String => String, nil}] everything in the home but the work directory: a file's text, a link's target, nil for a folder
  def contents
    Dir.glob("**/*", File::FNM_DOTMATCH, base: home).reject { it.start_with?(".local/") || File.basename(it) == "." }
       .to_h { |path| [path, text_of(File.join(home, path))] }
  end

  # @param path [String]
  # @return [String, nil]
  def text_of(path)
    return File.readlink(path) if File.symlink?(path)

    File.read(path) unless File.directory?(path)
  end

  # @param stop [Integer] which rename or delete the first run does not live to do
  # @param finished [Hash{String => String}] what a run nobody stopped leaves
  # @return [Array<String>] what is wrong after the first run, and after a second
  def problems_after(stop, finished)
    start_over
    found = []
    found << "it was not stopped" unless remove { |number, _| number == stop ? exit!(9) : true } == 9
    found << "lost #{lost}" if lost.any?
    found << "the next run failed" unless remove { true }.zero?
    found << "the next run left #{(contents.to_a - finished.to_a) + (finished.to_a - contents.to_a)}" unless contents == finished
    found
  end

  it "loses nothing of the user's, and is finished by the next run", :aggregate_failures do
    stops, finished = whole_run
    expect(stops.size).to be > 30
    expect(stops.to_h { |stop, path| ["#{stop} #{path}", problems_after(stop, finished)] }.reject { |_, found| found.empty? }).to eq({})
  end
end
