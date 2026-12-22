# frozen_string_literal: true

require "tty-prompt"
require_relative "../../../support/fake_agents"

# A home with dota's skills and somebody's own, and a PATH with nothing on it
# but fakes.
RSpec.shared_context "with a purging home" do
  subject(:purge) { Dot::Agent::Purge.new(paths:, reporter:, prompt:, runner:).call(**options) }

  include_context "with an agents home"

  let(:bin) { File.join(root, "bin") }
  let(:runner) { Dot::Agent::Sources::Runner.new(env: { "PATH" => bin }) }
  let(:prompt) { agreeing }
  let(:options) { { reset: true } }
  let(:backup) { Dir.glob(at(".local/share/dot-agent/purge-backup/*")).first }

  # @param answers [Array<Boolean>] one for each agent asked about; the last repeats
  # @return [TTY::Prompt]
  def agreeing(*answers)
    instance_double(TTY::Prompt).tap { allow(it).to receive(:yes?).and_return(*(answers.empty? ? [true] : answers)) }
  end

  # @return [Exception, nil]
  def attempt
    purge
    nil
  rescue Dot::Agent::Error, Interrupt => e
    e
  end

  # @return [Hash{String => String}] the home without the work directory and the profile
  def people = snapshot.reject { |path, _| path.start_with?(".local/", ".config/dot-agent/") }
end
