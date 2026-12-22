# frozen_string_literal: true

require "tty-prompt"
require_relative "../checkout/profile_repository"

# A home whose skills `dota local gather` copies into a real profile repository.
RSpec.shared_context "with a gathering home" do
  subject(:gather) { Dot::Agent::Gather.new(paths:, reporter:, prompt:).call(**options) }

  include_context "with a hermetic git"
  include_context "with an agents home"

  let(:prompt) { nil }
  let(:options) { {} }
  let(:old) { Time.utc(2026, 1, 1) }
  let(:new) { Time.utc(2026, 6, 1) }
  let(:vendored) { snapshot(File.join(profile, "src/vendor")).keys }
  let(:sources) { YAML.safe_load_file(paths.config_file)["sources"] }

  before do
    file(".config/dot-agent/profile/.gitignore", ".env*\n*.pem\nconfig/*.backup.on.*\n")
    HermeticGit.git(profile, "init", "--quiet", "--initial-branch", "main")
    HermeticGit.commit_all(profile)
  end

  # @return [Exception, nil]
  def attempt
    gather
    nil
  rescue Dot::Agent::Error, Interrupt => e
    e
  end

  # @param relative [String] a folder below the home, made a repository
  # @param origin [String]
  # @return [void]
  def checkout(relative, origin)
    HermeticGit.git(at(relative), "init", "--quiet")
    HermeticGit.git(at(relative), "remote", "add", "origin", origin)
  end

  # Answers `ask` from a list, and anything else with the block's value.
  #
  # @param answers [Array<String>]
  # @return [TTY::Prompt]
  def answering(*answers)
    instance_double(TTY::Prompt, yes?: false).tap { allow(it).to receive(:ask).and_return(*(answers.empty? ? [nil] : answers)) }
  end
end
