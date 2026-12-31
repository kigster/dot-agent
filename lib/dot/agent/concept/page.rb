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
        # @param intro [String] what the page is about, in a box above the legend; empty for none
        # @param explained [Hash{String => String}] below the legend, more about some of the swatches, by their names
        def initialize(template:, flowcharts:, title:, swatches:, offline: "", usage: {}, intro: "", explained: {})
          @template = template
          @flowcharts = flowcharts
          @title = title
          @swatches = swatches
          @offline = offline
          @usage = usage
          @intro = intro
          @explained = explained
        end

        # @return [String] the page; titles and sources are escaped before the template sees them
        # @raise [Error] when the template cannot be read
        def html
          charts = flowcharts.map { it.with(title: marked(it.title), source: ERB::Util.html_escape(it.source)) }
          ERB.new(File.read(template, encoding: Encoding::UTF_8), trim_mode: "-")
             .result_with_hash(charts:, title:, heading: marked(title), swatches:, offline:, usage: escaped(usage), intro: marked(intro), explained: escaped(explained))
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

        # @return [Hash{String => String}]
        attr_reader :explained

        # @param texts [Hash{String => String}]
        # @return [Hash{String => String}] the same as HTML
        def escaped(texts) = texts.to_h { |key, text| [ERB::Util.html_escape(key), marked(text)] }

        # @param text [String]
        # @return [String] the same as HTML, where the word dota has a colour of its own
        def marked(text) = ERB::Util.html_escape(text).gsub(/\bdota\b/, '<span class="dota">dota</span>')
      end
    end
  end
end
