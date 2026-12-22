# frozen_string_literal: true

require "set"

require_relative "merbmaid/types"
require_relative "merbmaid/canvas"
require_relative "merbmaid/parser"
require_relative "merbmaid/pathfinder"
require_relative "merbmaid/edge_routing"
require_relative "merbmaid/draw"
require_relative "merbmaid/grid"
require_relative "merbmaid/converter"
require_relative "merbmaid/sequence_renderer"
require_relative "merbmaid/class_diagram_renderer"
require_relative "merbmaid/er_diagram_renderer"

module Merbmaid
  VERSION = "0.1.0"

  # Render Mermaid diagram text to an ASCII/Unicode string.
  #
  # Auto-detects diagram type from the header line and dispatches to
  # the appropriate renderer.
  #
  #   Merbmaid.render("graph LR\n  A --> B", use_ascii: true)
  #
  def self.render(text, use_ascii: false, padding_x: 5, padding_y: 5, box_border_padding: 1)
    config = AsciiConfig.new(
      use_ascii: use_ascii,
      padding_x: padding_x,
      padding_y: padding_y,
      box_border_padding: box_border_padding,
      graph_direction: "TD",
    )

    diagram_type = detect_diagram_type(text)

    case diagram_type
    when :sequence
      SequenceRenderer.render(text, config)
    when :class
      ClassDiagramRenderer.render(text, config)
    when :er
      ErDiagramRenderer.render(text, config)
    else
      parsed = Parser.parse_mermaid(text)

      if parsed.direction == "LR" || parsed.direction == "RL"
        config.graph_direction = "LR"
      else
        config.graph_direction = "TD"
      end

      graph = Converter.convert_to_ascii_graph(parsed, config)
      Grid.create_mapping(graph)
      Draw.draw_graph(graph)

      if parsed.direction == "BT"
        Canvas.flip_canvas_vertically(graph.canvas)
      end

      Canvas.canvas_to_string(graph.canvas)
    end
  end

  def self.detect_diagram_type(text)
    first_line = text.strip.split(/[\n;]/)[0]&.strip&.downcase || ""

    return :sequence if first_line.match?(/\AsequenceDiagram\s*\z/i)
    return :class if first_line.match?(/\AclassDiagram\s*\z/i)
    return :er if first_line.match?(/\AerDiagram\s*\z/i)

    :flowchart
  end

  private_class_method :detect_diagram_type
end
