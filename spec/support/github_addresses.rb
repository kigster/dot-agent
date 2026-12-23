# frozen_string_literal: true

require "fileutils"
require "open3"
require_relative "fake_gh"
require_relative "../dot/agent/checkout/profile_repository"

# On top of "with a fake gh": repositories that are on GitHub before dota runs.
RSpec.shared_context "with github.com on this disk" do
  include_context "with a fake gh"

  let(:address) { "git@github.com:alan-turing/my-dot-agent-config" }
  let(:remote_subjects) { git_output(remote_repository, "log", "--format=%s") }

  # @param directory [String]
  # @return [String] what real git prints, STDERR included
  def git_output(directory, *) = Open3.capture2e(ProfileRepository::GIT, "-C", directory, *).first

  # Makes the repository GitHub holds.
  #
  # @param files [Hash{String => String}] committed on its branch `trunk`; none for a blank one
  # @return [void]
  def on_github(files = {})
    FileUtils.mkdir_p(File.dirname(remote_repository))
    ProfileRepository.git(root, "init", "--quiet", "--bare", "--initial-branch=#{files.empty? ? "main" : "trunk"}", remote_repository)
    return if files.empty?

    seed = File.join(root, "seed")
    files.each do |name, text|
      FileUtils.mkdir_p(File.dirname(File.join(seed, name)))
      File.write(File.join(seed, name), text)
    end
    ProfileRepository.git(seed, "init", "--quiet", "--initial-branch=trunk")
    ProfileRepository.git(seed, "add", "--all")
    ProfileRepository.git(seed, "commit", "--quiet", "-m", "Something else")
    ProfileRepository.git(seed, "push", "--quiet", remote_repository, "trunk", "trunk:other")
  end
end
