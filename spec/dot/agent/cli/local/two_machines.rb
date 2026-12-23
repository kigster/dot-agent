# frozen_string_literal: true

require "fileutils"
require_relative "../../../../support/fake_gh"
require_relative "../../checkout/profile_repository"

# A profile cloned on this machine and on another one, both from the same
# bare repository, and the manifest as dota writes it. Real git.
RSpec.shared_context "with a profile on two machines" do
  include_context "with a fake gh"

  let(:bare) { ProfileRepository.create(root) }
  let(:other) { File.join(root, "other-machine") }
  let(:path) { "config/file-manifest.csv" }
  let(:manifest) { File.join(profile, path) }
  let(:rule) { "#{path} merge=union\n" }

  before do
    world_environment.each { |key, value| set_environment_variable(key, value) }
    FileUtils.mkdir_p(File.dirname(profile))
    HermeticGit.git(root, "clone", "--quiet", bare, other)
    write(other, ".gitattributes", rule)
    write(other, path, table("mine" => "1", "tidy" => "1"))
    share("Install")
    HermeticGit.git(root, "clone", "--quiet", bare, profile)
  end

  # @param skills [Hash{String => String}] each with a digit of its digest
  # @return [Array<String>] rows as dota writes them
  def rows(skills) = skills.map { |name, digit| ".agents/skills/#{name}/SKILL.md,#{digit * 64},up\n" }

  # @param skills [Hash{String => String}]
  # @return [String]
  def table(skills) = ["path,sha256,source\n", *rows(skills)].join

  # @param directory [String] a clone
  # @param file [String]
  # @param text [String]
  # @return [void]
  def write(directory, file, text)
    FileUtils.mkdir_p(File.dirname(File.join(directory, file)))
    File.write(File.join(directory, file), text)
  end

  # Commits everything on the other machine and pushes it.
  #
  # @param message [String]
  # @return [void]
  def share(message)
    HermeticGit.commit_all(other, message)
    HermeticGit.git(other, "push", "--quiet", "origin", "HEAD")
  end

  # @param words [String]
  # @return [String] what it said
  def pull(words = "")
    run_command_and_stop("dota local pull #{words}", fail_on_error: false)
    last_command_started.stderr
  end

  # @param arguments [Array<String>]
  # @return [String]
  def here(*) = HermeticGit.git(profile, *).chomp

  # @return [String] the commit origin has
  def theirs = HermeticGit.git(bare, "rev-parse", "main").chomp
end
