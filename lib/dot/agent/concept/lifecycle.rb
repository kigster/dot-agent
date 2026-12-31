# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # The colours of `dota concept sdlc`: every label of the review cycle as
      # GitHub shows it. `pr-review-labels` is a standalone script, so its colours
      # are repeated here; `lifecycle_spec` compares the two.
      module Lifecycle
        # The ways to call the skill that takes a pull request along the cycle.
        #
        # @return [Hash{String => String}] what to type => what happens
        USAGE = {
          "/github-complete" => "Prints its help, and opens this page",
          "/github-complete 12" => "Takes the pull request or issue of that number, in the repository you are in, one step further",
          "/github-complete <URL>" => "The same, for a pull request or an issue of any repository on GitHub",
          "/github-complete anything-else" => "Says what is wrong, and prints its help"
        }.freeze

        # What the page is about.
        #
        # @return [String]
        INTRO = "The software development lifecycle implemented by this gem uses agents to advance a PR or a GitHub Issue one step further in " \
                "the state diagram shown below. It also assigns labels, which it auto-creates on the repo it's pointed at. When invoked " \
                "from a coding agent, the default repo is the repo the agent is running in. Or you can pass a full URL of an issue or a PR."

        # The two verdicts that let a pull request be merged, by the names of their swatches.
        #
        # @return [Hash{String => String}]
        EXPLAINED = {
          "approved" => "Nothing blocks the merge, and the reviewer has nothing left to improve: the change is well written, fully tested and easy to read.",
          "passed" => "Nothing blocks the merge, but the reviewer sees what could be better, and says so in comments. It is good enough to merge as it is."
        }.freeze

        # @return [String]
        BLACK = "#000000"

        # @return [String]
        WHITE = "#ffffff"

        # @return [Array<Swatch>] in the order of the legend
        SWATCHES = [
          ["work", "something to do", "#d0d0d0", BLACK],
          ["completed", "completed", "#00ff00", BLACK],
          ["started", "review-in-progress", "#ffbe20", BLACK],
          ["approved", "review-approved", "#0e8a16", WHITE],
          ["passed", "review-passed", "#e8e890", BLACK],
          ["rejected", "review-rejected", "#b60205", WHITE],
          ["addressed", "review-addressed", "#a2ff02", BLACK],
          ["secure", "review-opsec-ok", "#0e8a16", WHITE],
          ["insecure", "review-opsec-issue", "#ff9050", BLACK],
          ["low", "low-risk-ai-mergeable", "#c2e0c6", BLACK],
          ["human", "human-should-merge-this", "#c2e0c6", BLACK],
          ["resolved", "conflicts-resolved", "#008b75", BLACK],
          ["merged", "merged", "#8250df", WHITE]
        ].map { |name, label, box, text| Swatch.new(name:, label:, box:, text:, pill: name != "work") }.freeze
      end
    end
  end
end
