# frozen_string_literal: true

module Merbmaid
  # Logical grid coordinate -- nodes occupy 3x3 blocks on this grid.
  GridCoord = Struct.new(:x, :y)

  # Character-level coordinate on the 2D text canvas.
  DrawingCoord = Struct.new(:x, :y)

  # Direction constants model positions on a node's 3x3 grid block.
  # Each node occupies grid cells [x..x+2, y..y+2].
  # Directions are offsets into that block, used for edge attachment points.
  #
  #   (0,0) UL   (1,0) Up   (2,0) UR
  #   (0,1) Left (1,1) Mid  (2,1) Right
  #   (0,2) LL   (1,2) Down (2,2) LR
  Direction = Struct.new(:x, :y)

  UP          = Direction.new(1, 0).freeze
  DOWN        = Direction.new(1, 2).freeze
  LEFT        = Direction.new(0, 1).freeze
  RIGHT       = Direction.new(2, 1).freeze
  UPPER_RIGHT = Direction.new(2, 0).freeze
  UPPER_LEFT  = Direction.new(0, 0).freeze
  LOWER_RIGHT = Direction.new(2, 2).freeze
  LOWER_LEFT  = Direction.new(0, 2).freeze
  MIDDLE      = Direction.new(1, 1).freeze

  ALL_DIRECTIONS = [
    UP, DOWN, LEFT, RIGHT, UPPER_RIGHT, UPPER_LEFT, LOWER_RIGHT, LOWER_LEFT, MIDDLE,
  ].freeze

  # A node in the ASCII graph, positioned on the grid.
  AsciiNode = Struct.new(
    :name,            # Unique identity key (original node ID from parser)
    :display_label,   # Human-readable label for rendering inside the box
    :index,
    :grid_coord,
    :drawing_coord,
    :drawing,         # Canvas (2D array) for this node's box
    :drawn,
    :style_class_name,
    :style_class,
    keyword_init: true,
  )

  # Style class for colored node text.
  AsciiStyleClass = Struct.new(:name, :styles, keyword_init: true)

  EMPTY_STYLE = AsciiStyleClass.new(name: "", styles: {}).freeze

  # An edge in the ASCII graph, with a routed path.
  AsciiEdge = Struct.new(
    :from, :to, :text, :path, :label_line, :start_dir, :end_dir,
    keyword_init: true,
  )

  # A subgraph container with bounding box for rendering.
  AsciiSubgraph = Struct.new(
    :name, :nodes, :parent, :children,
    :min_x, :min_y, :max_x, :max_y,
    keyword_init: true,
  )

  # Configuration for ASCII rendering.
  AsciiConfig = Struct.new(
    :use_ascii,          # true = ASCII chars, false = Unicode box-drawing
    :padding_x,          # Horizontal spacing between nodes (default: 5)
    :padding_y,          # Vertical spacing between nodes (default: 5)
    :box_border_padding, # Padding inside node boxes (default: 1)
    :graph_direction,    # "LR" or "TD"
    keyword_init: true,
  )

  # Full ASCII graph state used during layout and rendering.
  AsciiGraph = Struct.new(
    :nodes, :edges, :canvas,
    :grid,          # Hash mapping [x,y] => AsciiNode
    :column_width,  # Hash mapping column_index => width
    :row_height,    # Hash mapping row_index => height
    :subgraphs,
    :config,
    :offset_x, :offset_y,
    keyword_init: true,
  )

  # -- Parsed graph types (from parser) --

  MermaidGraph = Struct.new(
    :direction, :nodes, :edges, :subgraphs,
    :class_defs, :class_assignments, :node_styles,
    keyword_init: true,
  )

  MermaidNode = Struct.new(:id, :label, :shape, keyword_init: true)

  MermaidEdge = Struct.new(
    :source, :target, :label, :style,
    :has_arrow_start, :has_arrow_end,
    keyword_init: true,
  )

  MermaidSubgraph = Struct.new(
    :id, :label, :node_ids, :children, :direction,
    keyword_init: true,
  )

  # Coordinate helpers

  def self.grid_coord_equals(a, b)
    a.x == b.x && a.y == b.y
  end

  def self.drawing_coord_equals(a, b)
    a.x == b.x && a.y == b.y
  end

  def self.grid_coord_direction(c, dir)
    GridCoord.new(c.x + dir.x, c.y + dir.y)
  end

  def self.grid_key(c)
    [c.x, c.y]
  end
end
