# frozen_string_literal: true

require "fileutils"
require_relative "fake_gh"
require_relative "hermetic_git"
require_relative "../dot/agent/checkout/profile_repository"

# On top of "with a fake gh": repositories that are on GitHub before dota runs.
RSpec.shared_context "with github.com on this disk" do
  include_context "with a fake gh"

  let(:address) { "git@github.com:alan-turing/my-dot-agent-config" }
  let(:remote_subjects) { HermeticGit.git(remote_repository, "log", "--format=%s") }

  # Makes the repository GitHub holds.
  #
  # @param files [Hash{String => String}] committed on its branch `trunk`; none for a blank one
  # @return [void]
  def on_github(files = {})
    FileUtils.mkdir_p(File.dirname(remote_repository))
    HermeticGit.git(root, "init", "--quiet", "--bare", "--initial-branch=#{files.empty? ? "main" : "trunk"}", remote_repository)
    return if files.empty?

    seed = File.join(root, "seed")
    files.each do |name, text|
      FileUtils.mkdir_p(File.dirname(File.join(seed, name)))
      File.write(File.join(seed, name), text)
    end
    HermeticGit.git(seed, "init", "--quiet", "--initial-branch=trunk")
    HermeticGit.git(seed, "add", "--all")
    HermeticGit.git(seed, "commit", "--quiet", "-m", "Something else")
    HermeticGit.git(seed, "push", "--quiet", remote_repository, "trunk", "trunk:other")
  end
end
