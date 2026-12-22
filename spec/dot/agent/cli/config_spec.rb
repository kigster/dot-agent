# frozen_string_literal: true

require "fileutils"

RSpec.describe Dot::Agent::CLI::Config, type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }

  before do
    FileUtils.mkdir_p(home)
    set_environment_variable("HOME", home)
    set_environment_variable("XDG_CONFIG_HOME", File.join(home, ".config"))
    set_environment_variable("DOT_AGENT_ROOT", expand_path("work"))
  end

  describe "config edit, which configure replaced" do
    before { run_command_and_stop("dota config edit", fail_on_error: false) }

    it { is_expected.not_to have_exit_status(0) }
  end

  describe "validate" do
    before { run_command_and_stop("dota config validate #{file}", fail_on_error: false) }

    let(:file) { expand_path("candidate.yml") }

    describe "when the file matches the schema" do
      let(:file) { expand_path("candidate.yml").tap { File.write(it, "sources: []\n") } }

      it { is_expected.to have_exit_status(0) }
      it { is_expected.to have_output(/is valid/) }
    end

    describe "when the file breaks the schema" do
      let(:file) { expand_path("candidate.yml").tap { File.write(it, "sources:\n  - name: x\n    type: nonsense\n") } }

      it { is_expected.to have_exit_status(78) }
      it { is_expected.to have_output(%r{/sources/0/type}) }
    end

    describe "when the file is missing" do
      it { is_expected.to have_exit_status(78) }
      it { is_expected.to have_output(/no configuration at/) }
    end

    describe "when the file is not YAML" do
      let(:file) { expand_path("candidate.yml").tap { File.write(it, "sources: [\n") } }

      it { is_expected.to have_exit_status(78) }
      it { is_expected.to have_output(/not valid YAML/) }
    end

    describe "when it is the example the gem ships" do
      let(:file) { Dot::Agent::Paths.default(home:).example_config }

      it { is_expected.to have_exit_status(0) }
    end

    describe "when a filter is no regular expression, which JSON Schema cannot check" do
      let(:file) do
        expand_path("candidate.yml").tap { File.write(it, "sources:\n  - name: x\n    type: skills\n    repo: r\n    include_skills: /(/\n") }
      end

      it { is_expected.to have_exit_status(78) }
      it { is_expected.to have_output(%r{/sources/0/include_skills is not a valid regular expression}) }
    end
  end

  describe "validate with no file" do
    before do
      install_profile(home, profile) if profile
      run_command_and_stop("dota config validate", fail_on_error: false)
    end

    let(:profile) { "sources: []\n" }

    it { is_expected.to have_exit_status(0) }
    it { is_expected.to have_output(/profile.config.configuration\.yml is valid/) }

    describe "when there is no profile" do
      let(:profile) { nil }

      it { is_expected.to have_exit_status(78) }
      it { is_expected.to have_output(/no profile at .*dota local generate/) }
    end
  end
end
