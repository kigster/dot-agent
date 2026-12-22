# frozen_string_literal: true

require "erb"

module Dot
  module Agent
    module Concept
      # The HTML page that draws the flowcharts with Mermaid. All of it but the
      # charts is in the template, `resources/concept/mermaid.html.erb`.
      class Page
        # @param template [String] the ERB file
        # @param flowcharts [Array<Flowchart>]
        def initialize(template:, flowcharts:)
          @template = template
          @flowcharts = flowcharts
        end

        # @return [String] the page; titles and sources are escaped before the template sees them
        # @raise [Error] when the template cannot be read
        def html
          charts = flowcharts.map { it.with(title: ERB::Util.html_escape(it.title), source: ERB::Util.html_escape(it.source)) }
          ERB.new(File.read(template, encoding: Encoding::UTF_8), trim_mode: "-").result_with_hash(charts:)
        rescue SystemCallError => e
          raise Error, "cannot read #{template} (#{e.message}); reinstall dot-agent"
        end

        private

        # @return [String]
        attr_reader :template

        # @return [Array<Flowchart>]
        attr_reader :flowcharts
      end
    end
  end
end
