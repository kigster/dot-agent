# frozen_string_literal: true

RSpec.describe Dot::Agent::Configure::Invocation do
  subject(:invocation) { described_class.new(argv:, typed:) }

  describe "when the program is the one typed" do
    let(:argv) { %w[/usr/bin/vim a.yml] }
    let(:typed) { %w[/usr/bin/vim a.yml] }

    its(:preview) { is_expected.to eq("/usr/bin/vim a.yml") }
  end

  describe "when a bare name was found elsewhere" do
    let(:argv) { ["/opt/bin/code", "--wait", "my file.yml"] }
    let(:typed) { ["code", "--wait", "my file.yml"] }

    its(:preview) { is_expected.to eq("code --wait my\\ file.yml (runs /opt/bin/code)") }
  end
end
