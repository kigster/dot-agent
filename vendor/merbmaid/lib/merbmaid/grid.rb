# frozen_string_literal: true

module Merbmaid
  module Grid
    # Convert a grid coordinate to a drawing (character) coordinate.
    def self.grid_to_drawing_coord(graph, c, dir = nil)
      target = dir ? GridCoord.new(c.x + dir.x, c.y + dir.y) : c

      x = 0
      (0...target.x).each { |col| x += graph.column_width[col] || 0 }

      y = 0
      (0...target.y).each { |row| y += graph.row_height[row] || 0 }

      col_w = graph.column_width[target.x] || 0
      row_h = graph.row_height[target.y] || 0

      DrawingCoord.new(
        x + col_w / 2 + graph.offset_x,
        y + row_h / 2 + graph.offset_y,
      )
    end

    # Convert a path of grid coords to drawing coords.
    def self.line_to_drawing(graph, line)
      line.map { |c| grid_to_drawing_coord(graph, c) }
    end

    # Reserve a 3x3 block in the grid for a node.
    def self.reserve_spot_in_grid(graph, node, requested)
      if graph.grid.key?(Merbmaid.grid_key(requested))
        if graph.config.graph_direction == "LR"
          return reserve_spot_in_grid(graph, node, GridCoord.new(requested.x, requested.y + 4))
        else
          return reserve_spot_in_grid(graph, node, GridCoord.new(requested.x + 4, requested.y))
        end
      end

      (0..2).each do |dx|
        (0..2).each do |dy|
          reserved = GridCoord.new(requested.x + dx, requested.y + dy)
          graph.grid[Merbmaid.grid_key(reserved)] = node
        end
      end

      node.grid_coord = requested
      requested
    end

    # Set column widths and row heights for a node's 3x3 grid block.
    def self.set_column_width(graph, node)
      gc = node.grid_coord
      padding = graph.config.box_border_padding

      col_widths = [1, 2 * padding + node.display_label.length, 1]
      row_heights = [1, 1 + 2 * padding, 1]

      col_widths.each_with_index do |w, idx|
        x_coord = gc.x + idx
        current = graph.column_width[x_coord] || 0
        graph.column_width[x_coord] = [current, w].max
      end

      row_heights.each_with_index do |h, idx|
        y_coord = gc.y + idx
        current = graph.row_height[y_coord] || 0
        graph.row_height[y_coord] = [current, h].max
      end

      if gc.x > 0
        current = graph.column_width[gc.x - 1] || 0
        graph.column_width[gc.x - 1] = [current, graph.config.padding_x].max
      end

      if gc.y > 0
        base_padding = graph.config.padding_y
        if has_incoming_edge_from_outside_subgraph?(graph, node)
          base_padding += 4
        end
        current = graph.row_height[gc.y - 1] || 0
        graph.row_height[gc.y - 1] = [current, base_padding].max
      end
    end

    # Ensure grid has width/height entries for all cells along an edge path.
    def self.increase_grid_size_for_path(graph, path)
      path.each do |c|
        graph.column_width[c.x] ||= graph.config.padding_x / 2
        graph.row_height[c.y] ||= graph.config.padding_y / 2
      end
    end

    # Calculate subgraph bounding boxes.
    def self.calculate_subgraph_bounding_boxes(graph)
      graph.subgraphs.each do |sg|
        calculate_subgraph_bounding_box(graph, sg)
      end
      ensure_subgraph_spacing(graph)
    end

    # Offset all drawing coordinates so subgraph borders don't go negative.
    def self.offset_drawing_for_subgraphs(graph)
      return if graph.subgraphs.empty?

      min_x = 0
      min_y = 0
      graph.subgraphs.each do |sg|
        min_x = [min_x, sg.min_x].min
        min_y = [min_y, sg.min_y].min
      end

      offset_x = -min_x
      offset_y = -min_y
      return if offset_x == 0 && offset_y == 0

      graph.offset_x = offset_x
      graph.offset_y = offset_y

      graph.subgraphs.each do |sg|
        sg.min_x += offset_x
        sg.min_y += offset_y
        sg.max_x += offset_x
        sg.max_y += offset_y
      end

      graph.nodes.each do |node|
        if node.drawing_coord
          node.drawing_coord.x += offset_x
          node.drawing_coord.y += offset_y
        end
      end
    end

    # Main layout orchestrator.
    def self.create_mapping(graph)
      dir = graph.config.graph_direction
      highest_position_per_level = Array.new(100, 0)

      nodes_found = Set.new
      root_nodes = []

      graph.nodes.each do |node|
        root_nodes.push(node) unless nodes_found.include?(node.name)
        nodes_found.add(node.name)
        get_children(graph, node).each { |child| nodes_found.add(child.name) }
      end

      has_external_roots = false
      has_subgraph_roots_with_edges = false
      root_nodes.each do |node|
        if node_in_any_subgraph?(graph, node)
          has_subgraph_roots_with_edges = true if get_children(graph, node).length > 0
        else
          has_external_roots = true
        end
      end
      should_separate = dir == "LR" && has_external_roots && has_subgraph_roots_with_edges

      if should_separate
        external_root_nodes = root_nodes.reject { |n| node_in_any_subgraph?(graph, n) }
        subgraph_root_nodes = root_nodes.select { |n| node_in_any_subgraph?(graph, n) }
      else
        external_root_nodes = root_nodes
        subgraph_root_nodes = []
      end

      external_root_nodes.each do |node|
        requested = if dir == "LR"
          GridCoord.new(0, highest_position_per_level[0])
        else
          GridCoord.new(highest_position_per_level[0], 0)
        end
        reserve_spot_in_grid(graph, graph.nodes[node.index], requested)
        highest_position_per_level[0] += 4
      end

      if should_separate && !subgraph_root_nodes.empty?
        subgraph_level = 4
        subgraph_root_nodes.each do |node|
          requested = if dir == "LR"
            GridCoord.new(subgraph_level, highest_position_per_level[subgraph_level])
          else
            GridCoord.new(highest_position_per_level[subgraph_level], subgraph_level)
          end
          reserve_spot_in_grid(graph, graph.nodes[node.index], requested)
          highest_position_per_level[subgraph_level] += 4
        end
      end

      graph.nodes.each do |node|
        gc = node.grid_coord
        child_level = dir == "LR" ? gc.x + 4 : gc.y + 4
        highest_position = highest_position_per_level[child_level]

        get_children(graph, node).each do |child|
          next unless child.grid_coord.nil?

          requested = if dir == "LR"
            GridCoord.new(child_level, highest_position)
          else
            GridCoord.new(highest_position, child_level)
          end
          reserve_spot_in_grid(graph, graph.nodes[child.index], requested)
          highest_position_per_level[child_level] = highest_position + 4
          highest_position = highest_position_per_level[child_level]
        end
      end

      graph.nodes.each { |node| set_column_width(graph, node) }

      graph.edges.each do |edge|
        EdgeRouting.determine_path(graph, edge)
        increase_grid_size_for_path(graph, edge.path)
        EdgeRouting.determine_label_line(graph, edge)
      end

      graph.nodes.each do |node|
        node.drawing_coord = grid_to_drawing_coord(graph, node.grid_coord)
        node.drawing = Draw.draw_box(node, graph)
      end

      Canvas.set_canvas_size_to_grid(graph.canvas, graph.column_width, graph.row_height)
      calculate_subgraph_bounding_boxes(graph)
      offset_drawing_for_subgraphs(graph)
    end

    # -- Private helpers --

    def self.node_in_any_subgraph?(graph, node)
      graph.subgraphs.any? { |sg| sg.nodes.include?(node) }
    end

    def self.get_node_subgraph(graph, node)
      graph.subgraphs.find { |sg| sg.nodes.include?(node) }
    end

    def self.has_incoming_edge_from_outside_subgraph?(graph, node)
      node_sg = get_node_subgraph(graph, node)
      return false unless node_sg

      has_external_edge = graph.edges.any? do |edge|
        edge.to.equal?(node) && get_node_subgraph(graph, edge.from) != node_sg
      end
      return false unless has_external_edge

      node_sg.nodes.each do |other_node|
        next if other_node.equal?(node) || !other_node.grid_coord

        other_has_external = graph.edges.any? do |edge|
          edge.to.equal?(other_node) && get_node_subgraph(graph, edge.from) != node_sg
        end
        return false if other_has_external && other_node.grid_coord.y < node.grid_coord.y
      end

      true
    end

    def self.calculate_subgraph_bounding_box(graph, sg)
      return if sg.nodes.empty?

      min_x = 1_000_000
      min_y = 1_000_000
      max_x = -1_000_000
      max_y = -1_000_000

      sg.children.each do |child|
        calculate_subgraph_bounding_box(graph, child)
        if child.nodes.length > 0
          min_x = [min_x, child.min_x].min
          min_y = [min_y, child.min_y].min
          max_x = [max_x, child.max_x].max
          max_y = [max_y, child.max_y].max
        end
      end

      sg.nodes.each do |node|
        next unless node.drawing_coord && node.drawing

        node_min_x = node.drawing_coord.x
        node_min_y = node.drawing_coord.y
        node_max_x = node_min_x + node.drawing.length - 1
        node_max_y = node_min_y + node.drawing[0].length - 1
        min_x = [min_x, node_min_x].min
        min_y = [min_y, node_min_y].min
        max_x = [max_x, node_max_x].max
        max_y = [max_y, node_max_y].max
      end

      subgraph_padding = 2
      subgraph_label_space = 2
      sg.min_x = min_x - subgraph_padding
      sg.min_y = min_y - subgraph_padding - subgraph_label_space
      sg.max_x = max_x + subgraph_padding
      sg.max_y = max_y + subgraph_padding
    end

    def self.ensure_subgraph_spacing(graph)
      min_spacing = 1
      root_subgraphs = graph.subgraphs.select { |sg| sg.parent.nil? && sg.nodes.length > 0 }

      root_subgraphs.each_with_index do |sg1, i|
        ((i + 1)...root_subgraphs.length).each do |j|
          sg2 = root_subgraphs[j]

          if sg1.min_x < sg2.max_x && sg1.max_x > sg2.min_x
            if sg1.max_y >= sg2.min_y - min_spacing && sg1.min_y < sg2.min_y
              sg2.min_y = sg1.max_y + min_spacing + 1
            elsif sg2.max_y >= sg1.min_y - min_spacing && sg2.min_y < sg1.min_y
              sg1.min_y = sg2.max_y + min_spacing + 1
            end
          end

          if sg1.min_y < sg2.max_y && sg1.max_y > sg2.min_y
            if sg1.max_x >= sg2.min_x - min_spacing && sg1.min_x < sg2.min_x
              sg2.min_x = sg1.max_x + min_spacing + 1
            elsif sg2.max_x >= sg1.min_x - min_spacing && sg2.min_x < sg1.min_x
              sg1.min_x = sg2.max_x + min_spacing + 1
            end
          end
        end
      end
    end

    def self.get_edges_from_node(graph, node)
      graph.edges.select { |e| e.from.name == node.name }
    end

    def self.get_children(graph, node)
      get_edges_from_node(graph, node).map(&:to)
    end

    private_class_method :node_in_any_subgraph?, :get_node_subgraph,
      :has_incoming_edge_from_outside_subgraph?,
      :calculate_subgraph_bounding_box, :ensure_subgraph_spacing,
      :get_edges_from_node, :get_children
  end
end
