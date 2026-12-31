# frozen_string_literal: true

require "erb"

module Dot
  module Agent
    module Concept
      # The HTML page that draws flowcharts with Mermaid. All of it but its title,
      # its colours and the charts is in the template, `resources/concept/mermaid.html.erb`.
      class Page
        # @param template [String] the ERB file
        # @param flowcharts [Array<Flowchart>]
        # @param title [String]
        # @param swatches [Array<Swatch>] what the classes of the flowcharts look like
        # @param offline [String] what to do when Mermaid does not load, beside going online; a sentence without its full stop
        # @param usage [Hash{String => String}] what to type => what happens, for a box at the top; empty for none
        # @param intro [String] a paragraph above the legend; empty for none
        def initialize(template:, flowcharts:, title:, swatches:, offline: "", usage: {}, intro: "")
          @template = template
          @flowcharts = flowcharts
          @title = title
          @swatches = swatches
          @offline = offline
          @usage = usage
          @intro = intro
        end

        # @return [String] the page; titles and sources are escaped before the template sees them
        # @raise [Error] when the template cannot be read
        def html
          charts = flowcharts.map { it.with(title: ERB::Util.html_escape(it.title), source: ERB::Util.html_escape(it.source)) }
          ERB.new(File.read(template, encoding: Encoding::UTF_8), trim_mode: "-").result_with_hash(charts:, title:, swatches:, offline:, usage: escaped_usage, intro: ERB::Util.html_escape(intro))
        rescue SystemCallError => e
          raise Error, "cannot read #{template} (#{e.message}); reinstall dot-agent"
        end

        private

        # @return [String]
        attr_reader :template

        # @return [Array<Flowchart>]
        attr_reader :flowcharts

        # @return [String]
        attr_reader :title

        # @return [Array<Swatch>]
        attr_reader :swatches

        # @return [String]
        attr_reader :offline

        # @return [Hash{String => String}]
        attr_reader :usage

        # @return [String]
        attr_reader :intro

        # @return [Hash{String => String}] {#usage} as HTML
        def escaped_usage = usage.to_h { |typed, meaning| [ERB::Util.html_escape(typed), ERB::Util.html_escape(meaning)] }
      end
    end
  end
end
