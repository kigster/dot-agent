# frozen_string_literal: true

require "stringio"

# The words of each question, and who may answer it. The keys are tried on a
# real terminal in generate_questions_spec.
RSpec.describe Dot::Agent::Publish::Consent do
  subject(:given) { described_class.new(reporter:, prompt:, yes:).given?(target) }

  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:prompt) { instance_double(Dot::Agent::TerminalPrompt, yes?: true) }
  let(:yes) { false }
  let(:doubt) { nil }
  let(:occupant) { nil }
  let(:target) { Dot::Agent::Publish::Target.new(remote: Dot::Agent::Checkout.repository("git@git.example.com:alan/config"), doubt:, occupant:) }

  before { given }

  it { expect(prompt).to have_received(:yes?).with("git@git.example.com:alan/config exists and is blank. Push your profile there?", default: true) }

  describe "when nobody can say whether it is private, even with -y" do
    let(:yes) { true }
    let(:doubt) { "only GitHub can be asked, through gh" }

    it { expect(prompt).to have_received(:yes?).with(/exists and is blank, and dota cannot tell whether it is private\. Push your profile there\?/, default: false) }
    it { expect(err.string).to include("cannot tell whether git@git.example.com:alan/config is public: only GitHub can be asked, through gh") }

    describe "and it holds something else" do
      let(:occupant) { Dot::Agent::Publish::Occupant.new(branch: "main", commit: "abc123", problems: ["no .dot-agent.yml"]) }

      it { expect(prompt).to have_received(:yes?).with("Overwrite git@git.example.com:alan/config with your profile, though dota cannot tell whether it is private?", default: false) }
    end
  end
end
