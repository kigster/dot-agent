# frozen_string_literal: true

module Merbmaid
  module EdgeRouting
    def self.get_opposite(d)
      return DOWN if d == UP
      return UP if d == DOWN
      return RIGHT if d == LEFT
      return LEFT if d == RIGHT
      return LOWER_LEFT if d == UPPER_RIGHT
      return LOWER_RIGHT if d == UPPER_LEFT
      return UPPER_LEFT if d == LOWER_RIGHT
      return UPPER_RIGHT if d == LOWER_LEFT

      MIDDLE
    end

    def self.dir_equals(a, b)
      a.x == b.x && a.y == b.y
    end

    # Determine 8-way direction from one coordinate to another.
    def self.determine_direction(from, to)
      if from.x == to.x
        from.y < to.y ? DOWN : UP
      elsif from.y == to.y
        from.x < to.x ? RIGHT : LEFT
      elsif from.x < to.x
        from.y < to.y ? LOWER_RIGHT : UPPER_RIGHT
      else
        from.y < to.y ? LOWER_LEFT : UPPER_LEFT
      end
    end

    # Determine preferred and alternative start/end directions for an edge.
    # Returns [preferred_start, preferred_end, alternative_start, alternative_end].
    def self.determine_start_and_end_dir(edge, graph_direction)
      if edge.from.equal?(edge.to)
        return self_reference_direction(graph_direction)
      end

      d = determine_direction(edge.from.grid_coord, edge.to.grid_coord)

      is_backwards = if graph_direction == "LR"
        dir_equals(d, LEFT) || dir_equals(d, UPPER_LEFT) || dir_equals(d, LOWER_LEFT)
      else
        dir_equals(d, UP) || dir_equals(d, UPPER_LEFT) || dir_equals(d, UPPER_RIGHT)
      end

      if dir_equals(d, LOWER_RIGHT)
        if graph_direction == "LR"
          [DOWN, LEFT, RIGHT, UP]
        else
          [RIGHT, UP, DOWN, LEFT]
        end
      elsif dir_equals(d, UPPER_RIGHT)
        if graph_direction == "LR"
          [UP, LEFT, RIGHT, DOWN]
        else
          [RIGHT, DOWN, UP, LEFT]
        end
      elsif dir_equals(d, LOWER_LEFT)
        if graph_direction == "LR"
          [DOWN, DOWN, LEFT, UP]
        else
          [LEFT, UP, DOWN, RIGHT]
        end
      elsif dir_equals(d, UPPER_LEFT)
        if graph_direction == "LR"
          [DOWN, DOWN, LEFT, DOWN]
        else
          [RIGHT, RIGHT, UP, RIGHT]
        end
      elsif is_backwards
        if graph_direction == "LR" && dir_equals(d, LEFT)
          [DOWN, DOWN, LEFT, RIGHT]
        elsif graph_direction == "TD" && dir_equals(d, UP)
          [RIGHT, RIGHT, UP, DOWN]
        else
          [d, get_opposite(d), d, get_opposite(d)]
        end
      else
        [d, get_opposite(d), d, get_opposite(d)]
      end
    end

    # Determine the path for an edge by trying two candidate routes
    # and picking the shorter one.
    def self.determine_path(graph, edge)
      preferred_dir, preferred_opposite_dir, alternative_dir, alternative_opposite_dir =
        determine_start_and_end_dir(edge, graph.config.graph_direction)

      pref_from = Merbmaid.grid_coord_direction(edge.from.grid_coord, preferred_dir)
      pref_to = Merbmaid.grid_coord_direction(edge.to.grid_coord, preferred_opposite_dir)
      preferred_path = Pathfinder.get_path(graph.grid, pref_from, pref_to)

      if preferred_path.nil?
        edge.start_dir = alternative_dir
        edge.end_dir = alternative_opposite_dir
        edge.path = []
        return
      end
      preferred_path = Pathfinder.merge_path(preferred_path)

      alt_from = Merbmaid.grid_coord_direction(edge.from.grid_coord, alternative_dir)
      alt_to = Merbmaid.grid_coord_direction(edge.to.grid_coord, alternative_opposite_dir)
      alternative_path = Pathfinder.get_path(graph.grid, alt_from, alt_to)

      if alternative_path.nil?
        edge.start_dir = preferred_dir
        edge.end_dir = preferred_opposite_dir
        edge.path = preferred_path
        return
      end
      alternative_path = Pathfinder.merge_path(alternative_path)

      if preferred_path.length <= alternative_path.length
        edge.start_dir = preferred_dir
        edge.end_dir = preferred_opposite_dir
        edge.path = preferred_path
      else
        edge.start_dir = alternative_dir
        edge.end_dir = alternative_opposite_dir
        edge.path = alternative_path
      end
    end

    # Find the best line segment to place a label on.
    def self.determine_label_line(graph, edge)
      return if edge.text.empty?

      len_label = edge.text.length
      prev_step = edge.path[0]
      largest_line = [prev_step, edge.path[1]]
      largest_line_size = 0

      (1...edge.path.length).each do |i|
        step = edge.path[i]
        line = [prev_step, step]
        line_width = calculate_line_width(graph, line)

        if line_width >= len_label
          largest_line = line
          break
        elsif line_width > largest_line_size
          largest_line_size = line_width
          largest_line = line
        end
        prev_step = step
      end

      min_x = [largest_line[0].x, largest_line[1].x].min
      max_x = [largest_line[0].x, largest_line[1].x].max
      middle_x = min_x + (max_x - min_x) / 2

      current = graph.column_width[middle_x] || 0
      graph.column_width[middle_x] = [current, len_label + 2].max

      edge.label_line = [largest_line[0], largest_line[1]]
    end

    def self.calculate_line_width(graph, line)
      total = 0
      start_x = [line[0].x, line[1].x].min
      end_x = [line[0].x, line[1].x].max
      (start_x..end_x).each do |x|
        total += graph.column_width[x] || 0
      end
      total
    end

    def self.self_reference_direction(graph_direction)
      if graph_direction == "LR"
        [RIGHT, DOWN, DOWN, RIGHT]
      else
        [DOWN, RIGHT, RIGHT, DOWN]
      end
    end

    private_class_method :calculate_line_width, :self_reference_direction
  end
end
