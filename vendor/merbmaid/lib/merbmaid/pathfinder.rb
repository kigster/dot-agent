# frozen_string_literal: true

module Merbmaid
  module Pathfinder
    # Simple min-heap priority queue for A* open set.
    class MinHeap
      def initialize
        @items = []
      end

      def length
        @items.length
      end

      def push(coord, priority)
        @items.push([coord, priority])
        bubble_up(@items.length - 1)
      end

      def pop
        return nil if @items.empty?

        top = @items[0]
        last = @items.pop
        if @items.length > 0
          @items[0] = last
          sink_down(0)
        end
        top
      end

      private

      def bubble_up(i)
        while i > 0
          parent = (i - 1) >> 1
          if @items[i][1] < @items[parent][1]
            @items[i], @items[parent] = @items[parent], @items[i]
            i = parent
          else
            break
          end
        end
      end

      def sink_down(i)
        n = @items.length
        loop do
          smallest = i
          left = 2 * i + 1
          right = 2 * i + 2
          smallest = left if left < n && @items[left][1] < @items[smallest][1]
          smallest = right if right < n && @items[right][1] < @items[smallest][1]
          if smallest != i
            @items[i], @items[smallest] = @items[smallest], @items[i]
            i = smallest
          else
            break
          end
        end
      end
    end

    # Manhattan distance with a +1 penalty when both dx and dy are non-zero.
    def self.heuristic(a, b)
      abs_x = (a.x - b.x).abs
      abs_y = (a.y - b.y).abs
      return abs_x + abs_y if abs_x == 0 || abs_y == 0

      abs_x + abs_y + 1
    end

    # 4-directional movement (no diagonals in grid pathfinding).
    MOVE_DIRS = [
      GridCoord.new(1, 0),
      GridCoord.new(-1, 0),
      GridCoord.new(0, 1),
      GridCoord.new(0, -1),
    ].freeze

    # Check if a grid cell is unoccupied and has non-negative coordinates.
    def self.free_in_grid?(grid, c)
      return false if c.x < 0 || c.y < 0

      !grid.key?(Merbmaid.grid_key(c))
    end

    # Find a path from `from` to `to` on the grid using A*.
    # Returns the path as an array of GridCoords, or nil if no path exists.
    def self.get_path(grid, from, to)
      pq = MinHeap.new
      pq.push(from, 0)

      from_key = Merbmaid.grid_key(from)
      cost_so_far = { from_key => 0 }
      came_from = { from_key => nil }

      while pq.length > 0
        current = pq.pop[0]

        if Merbmaid.grid_coord_equals(current, to)
          path = []
          c = current
          while c
            path.unshift(c)
            c = came_from[Merbmaid.grid_key(c)]
          end
          return path
        end

        current_key = Merbmaid.grid_key(current)
        current_cost = cost_so_far[current_key]

        MOVE_DIRS.each do |dir|
          nxt = GridCoord.new(current.x + dir.x, current.y + dir.y)

          next if !free_in_grid?(grid, nxt) && !Merbmaid.grid_coord_equals(nxt, to)

          new_cost = current_cost + 1
          next_key = Merbmaid.grid_key(nxt)
          existing_cost = cost_so_far[next_key]

          if existing_cost.nil? || new_cost < existing_cost
            cost_so_far[next_key] = new_cost
            priority = new_cost + heuristic(nxt, to)
            pq.push(nxt, priority)
            came_from[next_key] = current
          end
        end
      end

      nil
    end

    # Simplify a path by removing intermediate waypoints on straight segments.
    def self.merge_path(path)
      return path if path.length <= 2

      to_remove = Set.new
      step0 = path[0]
      step1 = path[1]

      (2...path.length).each do |idx|
        step2 = path[idx]
        prev_dx = step1.x - step0.x
        prev_dy = step1.y - step0.y
        dx = step2.x - step1.x
        dy = step2.y - step1.y

        if prev_dx == dx && prev_dy == dy
          to_remove.add(idx - 1)
        end

        step0 = step1
        step1 = step2
      end

      path.each_with_index.reject { |_, i| to_remove.include?(i) }.map(&:first)
    end
  end
end
