# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # The colours of `dota concept sdlc`: every label of the review cycle as
      # GitHub shows it. `pr-review-labels` is a standalone script, so its colours
      # are repeated here; `lifecycle_spec` compares the two.
      module Lifecycle
        # @return [String]
        BLACK = "#000000"

        # @return [String]
        WHITE = "#ffffff"

        # @return [Array<Swatch>] in the order of the legend
        SWATCHES = [
          ["work", "something to do", "#d0d0d0", BLACK],
          ["started", "review-in-progress", "#ffbe20", BLACK],
          ["approved", "review-approved", "#0e8a16", WHITE],
          ["passed", "review-passed", "#e8e890", BLACK],
          ["rejected", "review-rejected", "#b60205", WHITE],
          ["addressed", "review-addressed", "#a2ff02", BLACK],
          ["completed", "completed", "#00ff00", BLACK],
          ["secure", "review-opsec-ok", "#0e8a16", WHITE],
          ["insecure", "review-opsec-issue", "#ff9050", BLACK],
          ["low", "low-risk-ai-mergeable", "#c2e0c6", BLACK],
          ["human", "human-should-merge-this", "#c2e0c6", BLACK]
        ].map { |name, label, box, text| Swatch.new(name:, label:, box:, text:) }.freeze
      end
    end
  end
end
