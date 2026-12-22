# frozen_string_literal: true

module Merbmaid
  module Draw
    # Draw a node box with centered label text.
    def self.draw_box(node, graph)
      gc = node.grid_coord
      use_ascii = graph.config.use_ascii

      w = 0
      (0..1).each { |i| w += graph.column_width[gc.x + i] || 0 }
      h = 0
      (0..1).each { |i| h += graph.row_height[gc.y + i] || 0 }

      from = DrawingCoord.new(0, 0)
      to = DrawingCoord.new(w, h)
      box = Canvas.mk_canvas([from.x, to.x].max, [from.y, to.y].max)

      if !use_ascii
        ((from.x + 1)...to.x).each { |x| box[x][from.y] = "─" }
        ((from.x + 1)...to.x).each { |x| box[x][to.y] = "─" }
        ((from.y + 1)...to.y).each { |y| box[from.x][y] = "│" }
        ((from.y + 1)...to.y).each { |y| box[to.x][y] = "│" }
        box[from.x][from.y] = "┌"
        box[to.x][from.y] = "┐"
        box[from.x][to.y] = "└"
        box[to.x][to.y] = "┘"
      else
        ((from.x + 1)...to.x).each { |x| box[x][from.y] = "-" }
        ((from.x + 1)...to.x).each { |x| box[x][to.y] = "-" }
        ((from.y + 1)...to.y).each { |y| box[from.x][y] = "|" }
        ((from.y + 1)...to.y).each { |y| box[to.x][y] = "|" }
        box[from.x][from.y] = "+"
        box[to.x][from.y] = "+"
        box[from.x][to.y] = "+"
        box[to.x][to.y] = "+"
      end

      label = node.display_label
      text_y = from.y + h / 2
      text_x = from.x + w / 2 - (label.length + 1) / 2 + 1
      label.each_char.with_index do |ch, i|
        box[text_x + i][text_y] = ch
      end

      box
    end

    # Draw a multi-section box with horizontal dividers between sections.
    def self.draw_multi_box(sections, use_ascii, padding = 1)
      max_text_width = 0
      sections.each do |section|
        section.each { |line| max_text_width = [max_text_width, line.length].max }
      end
      inner_width = max_text_width + 2 * padding
      box_width = inner_width + 2

      total_lines = 0
      sections.each { |section| total_lines += [section.length, 1].max }
      num_dividers = sections.length - 1
      box_height = total_lines + num_dividers + 2

      h_line = use_ascii ? "-" : "─"
      v_line = use_ascii ? "|" : "│"
      tl = use_ascii ? "+" : "┌"
      tr = use_ascii ? "+" : "┐"
      bl = use_ascii ? "+" : "└"
      br = use_ascii ? "+" : "┘"
      div_l = use_ascii ? "+" : "├"
      div_r = use_ascii ? "+" : "┤"

      canvas = Canvas.mk_canvas(box_width - 1, box_height - 1)

      # Top border
      canvas[0][0] = tl
      (1...(box_width - 1)).each { |x| canvas[x][0] = h_line }
      canvas[box_width - 1][0] = tr

      # Bottom border
      canvas[0][box_height - 1] = bl
      (1...(box_width - 1)).each { |x| canvas[x][box_height - 1] = h_line }
      canvas[box_width - 1][box_height - 1] = br

      # Left and right borders
      (1...(box_height - 1)).each do |y|
        canvas[0][y] = v_line
        canvas[box_width - 1][y] = v_line
      end

      # Render sections with dividers
      row = 1
      sections.each_with_index do |section, s|
        lines = section.empty? ? [""] : section

        lines.each do |line|
          start_x = 1 + padding
          line.each_char.with_index do |ch, i|
            canvas[start_x + i][row] = ch
          end
          row += 1
        end

        if s < sections.length - 1
          canvas[0][row] = div_l
          (1...(box_width - 1)).each { |x| canvas[x][row] = h_line }
          canvas[box_width - 1][row] = div_r
          row += 1
        end
      end

      canvas
    end

    # Draw a line between two drawing coordinates.
    def self.draw_line(canvas, from, to, offset_from, offset_to, use_ascii)
      dir = EdgeRouting.determine_direction(from, to)
      drawn_coords = []

      h_char = use_ascii ? "-" : "─"
      v_char = use_ascii ? "|" : "│"
      bslash = use_ascii ? "\\" : "╲"
      fslash = use_ascii ? "/" : "╱"

      if EdgeRouting.dir_equals(dir, UP)
        y = from.y - offset_from
        while y >= to.y - offset_to
          drawn_coords.push(DrawingCoord.new(from.x, y))
          canvas[from.x][y] = v_char
          y -= 1
        end
      elsif EdgeRouting.dir_equals(dir, DOWN)
        y = from.y + offset_from
        while y <= to.y + offset_to
          drawn_coords.push(DrawingCoord.new(from.x, y))
          canvas[from.x][y] = v_char
          y += 1
        end
      elsif EdgeRouting.dir_equals(dir, LEFT)
        x = from.x - offset_from
        while x >= to.x - offset_to
          drawn_coords.push(DrawingCoord.new(x, from.y))
          canvas[x][from.y] = h_char
          x -= 1
        end
      elsif EdgeRouting.dir_equals(dir, RIGHT)
        x = from.x + offset_from
        while x <= to.x + offset_to
          drawn_coords.push(DrawingCoord.new(x, from.y))
          canvas[x][from.y] = h_char
          x += 1
        end
      elsif EdgeRouting.dir_equals(dir, UPPER_LEFT)
        x = from.x
        y = from.y - offset_from
        while x >= to.x - offset_to && y >= to.y - offset_to
          drawn_coords.push(DrawingCoord.new(x, y))
          canvas[x][y] = bslash
          x -= 1
          y -= 1
        end
      elsif EdgeRouting.dir_equals(dir, UPPER_RIGHT)
        x = from.x
        y = from.y - offset_from
        while x <= to.x + offset_to && y >= to.y - offset_to
          drawn_coords.push(DrawingCoord.new(x, y))
          canvas[x][y] = fslash
          x += 1
          y -= 1
        end
      elsif EdgeRouting.dir_equals(dir, LOWER_LEFT)
        x = from.x
        y = from.y + offset_from
        while x >= to.x - offset_to && y <= to.y + offset_to
          drawn_coords.push(DrawingCoord.new(x, y))
          canvas[x][y] = fslash
          x -= 1
          y += 1
        end
      elsif EdgeRouting.dir_equals(dir, LOWER_RIGHT)
        x = from.x
        y = from.y + offset_from
        while x <= to.x + offset_to && y <= to.y + offset_to
          drawn_coords.push(DrawingCoord.new(x, y))
          canvas[x][y] = bslash
          x += 1
          y += 1
        end
      end

      drawn_coords
    end

    # Draw a complete arrow (edge) between two nodes.
    # Returns 5 separate canvases for layered compositing.
    def self.draw_arrow(graph, edge)
      if edge.path.empty?
        empty = Canvas.copy_canvas(graph.canvas)
        return [empty, empty, empty, empty, empty]
      end

      label_canvas = draw_arrow_label(graph, edge)
      path_canvas, lines_drawn, line_dirs = draw_path(graph, edge.path)
      box_start_canvas = draw_box_start(graph, edge.path, lines_drawn[0])
      arrow_head_canvas = draw_arrow_head(
        graph, lines_drawn[lines_drawn.length - 1], line_dirs[line_dirs.length - 1]
      )
      corners_canvas = draw_corners(graph, edge.path)

      [path_canvas, box_start_canvas, arrow_head_canvas, corners_canvas, label_canvas]
    end

    # Draw subgraph border rectangle.
    def self.draw_subgraph_box(sg, graph)
      width = sg.max_x - sg.min_x
      height = sg.max_y - sg.min_y
      return Canvas.mk_canvas(0, 0) if width <= 0 || height <= 0

      from = DrawingCoord.new(0, 0)
      to = DrawingCoord.new(width, height)
      canvas = Canvas.mk_canvas(width, height)

      if !graph.config.use_ascii
        ((from.x + 1)...to.x).each { |x| canvas[x][from.y] = "─" }
        ((from.x + 1)...to.x).each { |x| canvas[x][to.y] = "─" }
        ((from.y + 1)...to.y).each { |y| canvas[from.x][y] = "│" }
        ((from.y + 1)...to.y).each { |y| canvas[to.x][y] = "│" }
        canvas[from.x][from.y] = "┌"
        canvas[to.x][from.y] = "┐"
        canvas[from.x][to.y] = "└"
        canvas[to.x][to.y] = "┘"
      else
        ((from.x + 1)...to.x).each { |x| canvas[x][from.y] = "-" }
        ((from.x + 1)...to.x).each { |x| canvas[x][to.y] = "-" }
        ((from.y + 1)...to.y).each { |y| canvas[from.x][y] = "|" }
        ((from.y + 1)...to.y).each { |y| canvas[to.x][y] = "|" }
        canvas[from.x][from.y] = "+"
        canvas[to.x][from.y] = "+"
        canvas[from.x][to.y] = "+"
        canvas[to.x][to.y] = "+"
      end

      canvas
    end

    # Draw a subgraph label centered in its header area.
    def self.draw_subgraph_label(sg, graph)
      width = sg.max_x - sg.min_x
      height = sg.max_y - sg.min_y
      return [Canvas.mk_canvas(0, 0), DrawingCoord.new(0, 0)] if width <= 0 || height <= 0

      canvas = Canvas.mk_canvas(width, height)
      label_y = 1
      label_x = width / 2 - sg.name.length / 2
      label_x = 1 if label_x < 1

      sg.name.each_char.with_index do |ch, i|
        canvas[label_x + i][label_y] = ch if label_x + i < width
      end

      [canvas, DrawingCoord.new(sg.min_x, sg.min_y)]
    end

    # Main draw function -- renders the entire graph onto the canvas.
    def self.draw_graph(graph)
      use_ascii = graph.config.use_ascii

      sorted_sgs = sort_subgraphs_by_depth(graph.subgraphs)
      sorted_sgs.each do |sg|
        sg_canvas = draw_subgraph_box(sg, graph)
        offset = DrawingCoord.new(sg.min_x, sg.min_y)
        graph.canvas = Canvas.merge_canvases(graph.canvas, offset, use_ascii, sg_canvas)
      end

      graph.nodes.each do |node|
        if !node.drawn && node.drawing_coord && node.drawing
          graph.canvas = Canvas.merge_canvases(graph.canvas, node.drawing_coord, use_ascii, node.drawing)
          node.drawn = true
        end
      end

      line_canvases = []
      corner_canvases = []
      arrow_head_canvases = []
      box_start_canvases = []
      label_canvases = []

      graph.edges.each do |edge|
        path_c, box_start_c, arrow_head_c, corners_c, label_c = draw_arrow(graph, edge)
        line_canvases.push(path_c)
        corner_canvases.push(corners_c)
        arrow_head_canvases.push(arrow_head_c)
        box_start_canvases.push(box_start_c)
        label_canvases.push(label_c)
      end

      zero = DrawingCoord.new(0, 0)
      graph.canvas = Canvas.merge_canvases(graph.canvas, zero, use_ascii, *line_canvases)
      graph.canvas = Canvas.merge_canvases(graph.canvas, zero, use_ascii, *corner_canvases)
      graph.canvas = Canvas.merge_canvases(graph.canvas, zero, use_ascii, *arrow_head_canvases)
      graph.canvas = Canvas.merge_canvases(graph.canvas, zero, use_ascii, *box_start_canvases)
      graph.canvas = Canvas.merge_canvases(graph.canvas, zero, use_ascii, *label_canvases)

      graph.subgraphs.each do |sg|
        next if sg.nodes.empty?

        label_canvas, offset = draw_subgraph_label(sg, graph)
        graph.canvas = Canvas.merge_canvases(graph.canvas, offset, use_ascii, label_canvas)
      end

      graph.canvas
    end

    # -- Private methods --

    def self.draw_path(graph, path)
      canvas = Canvas.copy_canvas(graph.canvas)
      previous_coord = path[0]
      lines_drawn = []
      line_dirs = []

      (1...path.length).each do |i|
        next_coord = path[i]
        prev_dc = Grid.grid_to_drawing_coord(graph, previous_coord)
        next_dc = Grid.grid_to_drawing_coord(graph, next_coord)

        if Merbmaid.drawing_coord_equals(prev_dc, next_dc)
          previous_coord = next_coord
          next
        end

        dir = EdgeRouting.determine_direction(previous_coord, next_coord)
        segment = draw_line(canvas, prev_dc, next_dc, 1, -1, graph.config.use_ascii)
        segment.push(prev_dc) if segment.empty?
        lines_drawn.push(segment)
        line_dirs.push(dir)
        previous_coord = next_coord
      end

      [canvas, lines_drawn, line_dirs]
    end

    def self.draw_box_start(graph, path, first_line)
      canvas = Canvas.copy_canvas(graph.canvas)
      return canvas if graph.config.use_ascii

      from = first_line[0]
      dir = EdgeRouting.determine_direction(path[0], path[1])

      if EdgeRouting.dir_equals(dir, UP)
        canvas[from.x][from.y + 1] = "┴"
      elsif EdgeRouting.dir_equals(dir, DOWN)
        canvas[from.x][from.y - 1] = "┬"
      elsif EdgeRouting.dir_equals(dir, LEFT)
        canvas[from.x + 1][from.y] = "┤"
      elsif EdgeRouting.dir_equals(dir, RIGHT)
        canvas[from.x - 1][from.y] = "├"
      end

      canvas
    end

    def self.draw_arrow_head(graph, last_line, fallback_dir)
      canvas = Canvas.copy_canvas(graph.canvas)
      return canvas if last_line.empty?

      from = last_line[0]
      last_pos = last_line[last_line.length - 1]
      dir = EdgeRouting.determine_direction(from, last_pos)
      dir = fallback_dir if last_line.length == 1 || EdgeRouting.dir_equals(dir, MIDDLE)

      char = if !graph.config.use_ascii
        resolve_unicode_arrow(dir, fallback_dir)
      else
        resolve_ascii_arrow(dir, fallback_dir)
      end

      canvas[last_pos.x][last_pos.y] = char
      canvas
    end

    def self.resolve_unicode_arrow(dir, fallback_dir)
      mapping = {
        UP => "▲", DOWN => "▼", LEFT => "◄", RIGHT => "►",
        UPPER_RIGHT => "◥", UPPER_LEFT => "◤",
        LOWER_RIGHT => "◢", LOWER_LEFT => "◣",
      }
      result = mapping.find { |d, _| EdgeRouting.dir_equals(dir, d) }&.last
      return result if result

      fallback = mapping.find { |d, _| EdgeRouting.dir_equals(fallback_dir, d) }&.last
      fallback || "●"
    end

    def self.resolve_ascii_arrow(dir, fallback_dir)
      mapping = { UP => "^", DOWN => "v", LEFT => "<", RIGHT => ">" }
      result = mapping.find { |d, _| EdgeRouting.dir_equals(dir, d) }&.last
      return result if result

      fallback = mapping.find { |d, _| EdgeRouting.dir_equals(fallback_dir, d) }&.last
      fallback || "*"
    end

    def self.draw_corners(graph, path)
      canvas = Canvas.copy_canvas(graph.canvas)

      (1...(path.length - 1)).each do |idx|
        coord = path[idx]
        dc = Grid.grid_to_drawing_coord(graph, coord)
        prev_dir = EdgeRouting.determine_direction(path[idx - 1], coord)
        next_dir = EdgeRouting.determine_direction(coord, path[idx + 1])

        corner = if !graph.config.use_ascii
          if (EdgeRouting.dir_equals(prev_dir, RIGHT) && EdgeRouting.dir_equals(next_dir, DOWN)) ||
             (EdgeRouting.dir_equals(prev_dir, UP) && EdgeRouting.dir_equals(next_dir, LEFT))
            "┐"
          elsif (EdgeRouting.dir_equals(prev_dir, RIGHT) && EdgeRouting.dir_equals(next_dir, UP)) ||
                (EdgeRouting.dir_equals(prev_dir, DOWN) && EdgeRouting.dir_equals(next_dir, LEFT))
            "┘"
          elsif (EdgeRouting.dir_equals(prev_dir, LEFT) && EdgeRouting.dir_equals(next_dir, DOWN)) ||
                (EdgeRouting.dir_equals(prev_dir, UP) && EdgeRouting.dir_equals(next_dir, RIGHT))
            "┌"
          elsif (EdgeRouting.dir_equals(prev_dir, LEFT) && EdgeRouting.dir_equals(next_dir, UP)) ||
                (EdgeRouting.dir_equals(prev_dir, DOWN) && EdgeRouting.dir_equals(next_dir, RIGHT))
            "└"
          else
            "+"
          end
        else
          "+"
        end

        canvas[dc.x][dc.y] = corner
      end

      canvas
    end

    def self.draw_arrow_label(graph, edge)
      canvas = Canvas.copy_canvas(graph.canvas)
      return canvas if edge.text.empty?

      drawing_line = Grid.line_to_drawing(graph, edge.label_line)
      draw_text_on_line(canvas, drawing_line, edge.text)
      canvas
    end

    def self.draw_text_on_line(canvas, line, label)
      return if line.length < 2

      min_x = [line[0].x, line[1].x].min
      max_x = [line[0].x, line[1].x].max
      min_y = [line[0].y, line[1].y].min
      max_y = [line[0].y, line[1].y].max
      middle_x = min_x + (max_x - min_x) / 2
      middle_y = min_y + (max_y - min_y) / 2
      start_x = middle_x - label.length / 2
      Canvas.draw_text(canvas, DrawingCoord.new(start_x, middle_y), label)
    end

    def self.sort_subgraphs_by_depth(subgraphs)
      depth_fn = ->(sg) { sg.parent.nil? ? 0 : 1 + depth_fn.call(sg.parent) }
      subgraphs.sort_by { |sg| depth_fn.call(sg) }
    end

    private_class_method :draw_path, :draw_box_start, :draw_arrow_head,
      :resolve_unicode_arrow, :resolve_ascii_arrow, :draw_corners,
      :draw_arrow_label, :draw_text_on_line, :sort_subgraphs_by_depth
  end
end
