# frozen_string_literal: true

module Merbmaid
  module Canvas
    # Create a blank canvas filled with spaces.
    # Dimensions are inclusive: mk_canvas(3, 2) creates a 4x3 grid (indices 0..3, 0..2).
    def self.mk_canvas(x, y)
      Array.new(x + 1) { Array.new(y + 1, " ") }
    end

    # Create a blank canvas with the same dimensions as the given canvas.
    def self.copy_canvas(source)
      max_x, max_y = get_canvas_size(source)
      mk_canvas(max_x, max_y)
    end

    # Returns [max_x, max_y] -- the highest valid indices in each dimension.
    def self.get_canvas_size(canvas)
      [canvas.length - 1, (canvas[0]&.length || 1) - 1]
    end

    # Grow the canvas to fit at least (new_x, new_y), preserving existing content.
    # Mutates the canvas in place and returns it.
    def self.increase_size(canvas, new_x, new_y)
      curr_x, curr_y = get_canvas_size(canvas)
      target_x = [new_x, curr_x].max
      target_y = [new_y, curr_y].max
      grown = mk_canvas(target_x, target_y)

      grown.each_with_index do |col, x|
        col.each_index do |y|
          if x < canvas.length && y < canvas[0].length
            grown[x][y] = canvas[x][y]
          end
        end
      end

      canvas.replace(grown)
      canvas
    end

    # Unicode box-drawing characters that participate in junction merging.
    JUNCTION_CHARS = Set.new(%w[─ │ ┌ ┐ └ ┘ ├ ┤ ┬ ┴ ┼ ╴ ╵ ╶ ╷]).freeze

    def self.junction_char?(c)
      JUNCTION_CHARS.include?(c)
    end

    # When two junction characters overlap during canvas merging,
    # resolve them to the correct combined junction.
    JUNCTION_MAP = {
      "─" => { "│" => "┼", "┌" => "┬", "┐" => "┬", "└" => "┴", "┘" => "┴", "├" => "┼", "┤" => "┼", "┬" => "┬", "┴" => "┴" },
      "│" => { "─" => "┼", "┌" => "├", "┐" => "┤", "└" => "├", "┘" => "┤", "├" => "├", "┤" => "┤", "┬" => "┼", "┴" => "┼" },
      "┌" => { "─" => "┬", "│" => "├", "┐" => "┬", "└" => "├", "┘" => "┼", "├" => "├", "┤" => "┼", "┬" => "┬", "┴" => "┼" },
      "┐" => { "─" => "┬", "│" => "┤", "┌" => "┬", "└" => "┼", "┘" => "┤", "├" => "┼", "┤" => "┤", "┬" => "┬", "┴" => "┼" },
      "└" => { "─" => "┴", "│" => "├", "┌" => "├", "┐" => "┼", "┘" => "┴", "├" => "├", "┤" => "┼", "┬" => "┼", "┴" => "┴" },
      "┘" => { "─" => "┴", "│" => "┤", "┌" => "┼", "┐" => "┤", "└" => "┴", "├" => "┼", "┤" => "┤", "┬" => "┼", "┴" => "┴" },
      "├" => { "─" => "┼", "│" => "├", "┌" => "├", "┐" => "┼", "└" => "├", "┘" => "┼", "┤" => "┼", "┬" => "┼", "┴" => "┼" },
      "┤" => { "─" => "┼", "│" => "┤", "┌" => "┼", "┐" => "┤", "└" => "┼", "┘" => "┤", "├" => "┼", "┬" => "┼", "┴" => "┼" },
      "┬" => { "─" => "┬", "│" => "┼", "┌" => "┬", "┐" => "┬", "└" => "┼", "┘" => "┼", "├" => "┼", "┤" => "┼", "┴" => "┼" },
      "┴" => { "─" => "┴", "│" => "┼", "┌" => "┼", "┐" => "┼", "└" => "┴", "┘" => "┴", "├" => "┼", "┤" => "┼", "┬" => "┼" },
    }.freeze

    def self.merge_junctions(c1, c2)
      JUNCTION_MAP.dig(c1, c2) || c1
    end

    # Merge overlay canvases onto a base canvas at the given offset.
    # Non-space characters in overlays overwrite the base.
    # When both characters are Unicode junction chars, they're merged intelligently.
    def self.merge_canvases(base, offset, use_ascii, *overlays)
      max_x, max_y = get_canvas_size(base)
      overlays.each do |overlay|
        o_x, o_y = get_canvas_size(overlay)
        max_x = [max_x, o_x + offset.x].max
        max_y = [max_y, o_y + offset.y].max
      end

      merged = mk_canvas(max_x, max_y)

      # Copy base
      (0..max_x).each do |x|
        (0..max_y).each do |y|
          if x < base.length && y < base[0].length
            merged[x][y] = base[x][y]
          end
        end
      end

      # Apply overlays
      overlays.each do |overlay|
        overlay.each_with_index do |col, x|
          col.each_with_index do |c, y|
            next if c == " "

            mx = x + offset.x
            my = y + offset.y
            current = merged[mx][my]
            if !use_ascii && junction_char?(c) && junction_char?(current)
              merged[mx][my] = merge_junctions(current, c)
            else
              merged[mx][my] = c
            end
          end
        end
      end

      merged
    end

    # Convert the canvas to a multi-line string (row by row, left to right).
    def self.canvas_to_string(canvas)
      max_x, max_y = get_canvas_size(canvas)
      lines = (0..max_y).map do |y|
        (0..max_x).map { |x| canvas[x][y] }.join
      end
      lines.join("\n")
    end

    # Characters that change meaning when the Y-axis is flipped.
    VERTICAL_FLIP_MAP = {
      "▲" => "▼", "▼" => "▲",
      "◤" => "◣", "◣" => "◤",
      "◥" => "◢", "◢" => "◥",
      "^" => "v", "v" => "^",
      "┌" => "└", "└" => "┌",
      "┐" => "┘", "┘" => "┐",
      "┬" => "┴", "┴" => "┬",
      "╵" => "╷", "╷" => "╵",
    }.freeze

    # Flip the canvas vertically (mirror across the horizontal center).
    # Mutates the canvas in place and returns it.
    def self.flip_canvas_vertically(canvas)
      canvas.each { |col| col.reverse! }

      canvas.each do |col|
        col.each_with_index do |c, y|
          flipped = VERTICAL_FLIP_MAP[c]
          col[y] = flipped if flipped
        end
      end

      canvas
    end

    # Draw text string onto the canvas starting at the given coordinate.
    def self.draw_text(canvas, start, text)
      increase_size(canvas, start.x + text.length, start.y)
      text.each_char.with_index do |ch, i|
        canvas[start.x + i][start.y] = ch
      end
    end

    # Set the canvas size to fit all grid columns and rows.
    def self.set_canvas_size_to_grid(canvas, column_width, row_height)
      max_x = column_width.values.sum
      max_y = row_height.values.sum
      increase_size(canvas, max_x - 1, max_y - 1)
    end
  end
end
