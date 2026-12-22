# frozen_string_literal: true

module Dot
  module Agent
    # Every command `dota` answers to.
    module CLI
      extend Dry::CLI::Registry

      Dry::CLI::Help.configure do
        title "dota"
        description "Create and manage this machine's agentic environment: coding agents, executables, " \
                    "skills and plugins, from one configuration file."
        epilogue "https://github.com/kigster/dot-agent"

        # A pseudo-terminal can report 0 columns; fall back to 80 then.
        columns = IO.console&.winsize&.last.to_i
        columns = 80 if columns < 40
        width [columns - 6, 120].min
        exit_code_without_arguments 0

        styles do
          heading :bold, :cyan, case: :UPPERCASE
          usage :yellow
          example :yellow
          option :green
          example_comment :bright_black
        end
      end

      register "concept", Concept do |concept|
        concept.register "explain", Concept::Explain
        concept.register "show", Concept::Show
        concept.register "mermaid", Concept::Mermaid
      end
      register "generate", Generate
      register "install", Install
      register "refresh", Refresh
      register "list", List
      register "agents", Agents
      register "executables", Executables
      register "examples", Examples
      register "config" do |config|
        config.register "validate", Config::Validate
      end
      register "version", Version, aliases: ["-V", "--version"]
      register "completion", Dry::CLI::Autocomplete::Command[self, program_name: "dota"]
      register "checkout", Checkout
      register "configure", Configure
    end
  end
end
