# frozen_string_literal: true

module Merbmaid
  module ClassDiagramRenderer
    # -- Types --
    ClassMember = Struct.new(:visibility, :name, :type, :is_static, :is_abstract, keyword_init: true)
    ClassNode = Struct.new(:id, :label, :annotation, :attributes, :methods, keyword_init: true)
    ClassRelationship = Struct.new(:from, :to, :type, :marker_at, :label,
      :from_cardinality, :to_cardinality, keyword_init: true)
    ClassNamespace = Struct.new(:name, :class_ids, keyword_init: true)
    ClassDiagram = Struct.new(:classes, :relationships, :namespaces, keyword_init: true)

    # -- Parser --

    def self.parse_class_diagram(lines)
      diagram = ClassDiagram.new(classes: [], relationships: [], namespaces: [])
      class_map = {}
      current_namespace = nil
      current_class = nil
      brace_depth = 0

      (1...lines.length).each do |i|
        line = lines[i]

        if current_class && brace_depth > 0
          if line == "}"
            brace_depth -= 1
            current_class = nil if brace_depth == 0
            next
          end

          annot_match = line.match(/\A<<(\w+)>>\z/)
          if annot_match
            current_class.annotation = annot_match[1]
            next
          end

          member = parse_member(line)
          if member
            if member[:is_method]
              current_class.methods.push(member[:member])
            else
              current_class.attributes.push(member[:member])
            end
          end
          next
        end

        ns_match = line.match(/\Anamespace\s+(\S+)\s*\{\z/)
        if ns_match
          current_namespace = ClassNamespace.new(name: ns_match[1], class_ids: [])
          next
        end

        if line == "}" && current_namespace
          diagram.namespaces.push(current_namespace)
          current_namespace = nil
          next
        end

        class_block_match = line.match(/\Aclass\s+(\S+?)(?:\s*~(\w+)~)?\s*\{\z/)
        if class_block_match
          id = class_block_match[1]
          generic = class_block_match[2]
          cls = ensure_class(class_map, id)
          cls.label = "#{id}<#{generic}>" if generic
          current_class = cls
          brace_depth = 1
          current_namespace&.class_ids&.push(id)
          next
        end

        class_only_match = line.match(/\Aclass\s+(\S+?)(?:\s*~(\w+)~)?\s*\z/)
        if class_only_match
          id = class_only_match[1]
          generic = class_only_match[2]
          cls = ensure_class(class_map, id)
          cls.label = "#{id}<#{generic}>" if generic
          current_namespace&.class_ids&.push(id)
          next
        end

        inline_annot_match = line.match(/\Aclass\s+(\S+?)\s*\{\s*<<(\w+)>>\s*\}\z/)
        if inline_annot_match
          cls = ensure_class(class_map, inline_annot_match[1])
          cls.annotation = inline_annot_match[2]
          next
        end

        inline_attr_match = line.match(/\A(\S+?)\s*:\s*(.+)\z/)
        if inline_attr_match
          rest = inline_attr_match[2]
          unless rest.match?(/<\|--|--|\*--|o--|-->|\.\.>|\.\.\|>/)
            cls = ensure_class(class_map, inline_attr_match[1])
            member = parse_member(rest)
            if member
              if member[:is_method]
                cls.methods.push(member[:member])
              else
                cls.attributes.push(member[:member])
              end
            end
            next
          end
        end

        rel = parse_relationship(line)
        if rel
          ensure_class(class_map, rel.from)
          ensure_class(class_map, rel.to)
          diagram.relationships.push(rel)
          next
        end
      end

      diagram.classes = class_map.values
      diagram
    end

    def self.ensure_class(class_map, id)
      class_map[id] ||= ClassNode.new(id: id, label: id, attributes: [], methods: [])
    end

    def self.parse_member(line)
      trimmed = line.strip.chomp(";")
      return nil if trimmed.empty?

      visibility = ""
      rest = trimmed
      if rest.match?(/\A[+\-#~]/)
        visibility = rest[0]
        rest = rest[1..].strip
      end

      method_match = rest.match(/\A(.+?)\(([^)]*)\)(?:\s*(.+))?\z/)
      if method_match
        name = method_match[1].strip
        type = method_match[3]&.strip
        is_static = name.end_with?("$") || rest.include?("$")
        is_abstract = name.end_with?("*") || rest.include?("*")
        return {
          member: ClassMember.new(
            visibility: visibility, name: name.sub(/[$*]\z/, ""),
            type: type && !type.empty? ? type : nil,
            is_static: is_static, is_abstract: is_abstract,
          ),
          is_method: true,
        }
      end

      parts = rest.split(/\s+/)
      if parts.length >= 2
        type = parts[0]
        name = parts[1..].join(" ")
      else
        name = parts[0] || rest
        type = nil
      end

      is_static = name.end_with?("$")
      is_abstract = name.end_with?("*")

      {
        member: ClassMember.new(
          visibility: visibility, name: name.sub(/[$*]\z/, ""),
          type: type && !type.empty? ? type : nil,
          is_static: is_static, is_abstract: is_abstract,
        ),
        is_method: false,
      }
    end

    ARROW_MAP = {
      "<|--" => { type: "inheritance", marker_at: "from" },
      "<|.." => { type: "realization", marker_at: "from" },
      "*--" => { type: "composition", marker_at: "from" },
      "--*" => { type: "composition", marker_at: "to" },
      "o--" => { type: "aggregation", marker_at: "from" },
      "--o" => { type: "aggregation", marker_at: "to" },
      "-->" => { type: "association", marker_at: "to" },
      "..>" => { type: "dependency", marker_at: "to" },
      "..|>" => { type: "realization", marker_at: "to" },
      "--" => { type: "association", marker_at: "to" },
    }.freeze

    def self.parse_relationship(line)
      match = line.match(
        /\A(\S+?)\s+(?:"([^"]*?)"\s+)?(<\|--\s*|<\|\.\.|\*--|o--|-->|--\*|--o|--|>\s*|\.\.>|\.\.\|>|--)\s+(?:"([^"]*?)"\s+)?(\S+?)(?:\s*:\s*(.+))?\z/
      )
      return nil unless match

      from = match[1]
      from_cardinality = match[2] && !match[2].empty? ? match[2] : nil
      arrow = match[3].strip
      to_cardinality = match[4] && !match[4].empty? ? match[4] : nil
      to = match[5]
      label = match[6]&.strip
      label = nil if label&.empty?

      parsed = ARROW_MAP[arrow]
      return nil unless parsed

      ClassRelationship.new(
        from: from, to: to, type: parsed[:type], marker_at: parsed[:marker_at],
        label: label, from_cardinality: from_cardinality, to_cardinality: to_cardinality,
      )
    end

    private_class_method :ensure_class, :parse_member, :parse_relationship

    # -- Renderer --

    def self.format_member(m)
      vis = m.visibility || ""
      type = m.type ? ": #{m.type}" : ""
      "#{vis}#{m.name}#{type}"
    end

    def self.build_class_sections(cls)
      header = []
      header.push("<<#{cls.annotation}>>") if cls.annotation
      header.push(cls.label)

      attrs = cls.attributes.map { |m| format_member(m) }
      methods = cls.methods.map { |m| format_member(m) }

      return [header] if attrs.empty? && methods.empty?
      return [header, attrs] if methods.empty?

      [header, attrs, methods]
    end

    def self.get_marker_shape(type, use_ascii, direction = nil)
      case type
      when "inheritance", "realization"
        case direction
        when "down" then use_ascii ? "^" : "△"
        when "up" then use_ascii ? "v" : "▽"
        when "left" then use_ascii ? ">" : "◁"
        else use_ascii ? "<" : "▷"
        end
      when "composition"
        use_ascii ? "*" : "◆"
      when "aggregation"
        use_ascii ? "o" : "◇"
      when "association", "dependency"
        case direction
        when "down" then use_ascii ? "v" : "▼"
        when "up" then use_ascii ? "^" : "▲"
        when "left" then use_ascii ? "<" : "◀"
        else use_ascii ? ">" : "▶"
        end
      end
    end

    def self.render(text, config)
      lines = text.split("\n").map(&:strip).reject { |l| l.empty? || l.start_with?("%%") }
      diagram = parse_class_diagram(lines)

      return "" if diagram.classes.empty?

      use_ascii = config.use_ascii
      h_gap = 4
      v_gap = 3

      class_sections = {}
      class_box_w = {}
      class_box_h = {}

      diagram.classes.each do |cls|
        sections = build_class_sections(cls)
        class_sections[cls.id] = sections

        max_text_w = 0
        sections.each { |s| s.each { |l| max_text_w = [max_text_w, l.length].max } }
        box_w = max_text_w + 4

        total_lines = 0
        sections.each { |s| total_lines += [s.length, 1].max }
        box_h = total_lines + (sections.length - 1) + 2

        class_box_w[cls.id] = box_w
        class_box_h[cls.id] = box_h
      end

      class_by_id = {}
      diagram.classes.each { |c| class_by_id[c.id] = c }

      parents = {}
      children_map = {}

      diagram.relationships.each do |rel|
        is_hierarchical = %w[inheritance realization].include?(rel.type)
        parent_id = is_hierarchical && rel.marker_at == "to" ? rel.to : rel.from
        child_id = is_hierarchical && rel.marker_at == "to" ? rel.from : rel.to

        (parents[child_id] ||= Set.new).add(parent_id)
        (children_map[parent_id] ||= Set.new).add(child_id)
      end

      level = {}
      roots = diagram.classes.select { |c| !parents.key?(c.id) || parents[c.id].empty? }
      queue = roots.map(&:id)
      queue.each { |id| level[id] = 0 }

      level_cap = diagram.classes.length - 1
      qi = 0
      while qi < queue.length
        id = queue[qi]
        qi += 1
        child_set = children_map[id]
        next unless child_set

        child_set.each do |child_id|
          new_level = (level[id] || 0) + 1
          next if new_level > level_cap

          if !level.key?(child_id) || level[child_id] < new_level
            level[child_id] = new_level
            queue.push(child_id)
          end
        end
      end

      diagram.classes.each { |cls| level[cls.id] ||= 0 }

      max_level = level.values.max || 0
      level_groups = Array.new(max_level + 1) { [] }
      diagram.classes.each { |cls| level_groups[level[cls.id]].push(cls.id) }

      placed = {}
      current_y = 0

      (0..max_level).each do |lv|
        group = level_groups[lv]
        next if group.empty?

        current_x = 0
        max_h = 0

        group.each do |id|
          w = class_box_w[id]
          h = class_box_h[id]
          placed[id] = { cls: class_by_id[id], sections: class_sections[id],
                         x: current_x, y: current_y, width: w, height: h }
          current_x += w + h_gap
          max_h = [max_h, h].max
        end

        current_y += max_h + v_gap
      end

      total_w = 0
      total_h = 0
      placed.each_value do |p|
        total_w = [total_w, p[:x] + p[:width]].max
        total_h = [total_h, p[:y] + p[:height]].max
      end
      total_w += 4
      total_h += 2

      canvas = Canvas.mk_canvas(total_w - 1, total_h - 1)

      placed.each_value do |p|
        box_canvas = Draw.draw_multi_box(p[:sections], use_ascii)
        box_canvas.each_with_index do |col, bx|
          col.each_with_index do |ch, by|
            next if ch == " "

            cx = p[:x] + bx
            cy = p[:y] + by
            canvas[cx][cy] = ch if cx < total_w && cy < total_h
          end
        end
      end

      h_ch = use_ascii ? "-" : "─"
      v_ch = use_ascii ? "|" : "│"
      dash_h = use_ascii ? "." : "╌"
      dash_v = use_ascii ? ":" : "┊"

      diagram.relationships.each do |rel|
        from_p = placed[rel.from]
        to_p = placed[rel.to]
        next unless from_p && to_p

        is_dashed = %w[dependency realization].include?(rel.type)
        line_h = is_dashed ? dash_h : h_ch
        line_v = is_dashed ? dash_v : v_ch

        from_cx = from_p[:x] + from_p[:width] / 2
        from_by = from_p[:y] + from_p[:height] - 1
        to_cx = to_p[:x] + to_p[:width] / 2
        to_ty = to_p[:y]

        if from_by < to_ty
          mid_y = from_by + (to_ty - from_by) / 2

          ((from_by + 1)..mid_y).each { |y| canvas[from_cx][y] = line_v if y < total_h }

          if from_cx != to_cx
            lx = [from_cx, to_cx].min
            rx = [from_cx, to_cx].max
            (lx..rx).each { |x| canvas[x][mid_y] = line_h if x < total_w && mid_y < total_h }
            unless use_ascii
              if mid_y < total_h
                if from_cx < to_cx
                  canvas[from_cx][mid_y] = "└"
                  canvas[to_cx][mid_y] = "┐"
                else
                  canvas[from_cx][mid_y] = "┘"
                  canvas[to_cx][mid_y] = "┌"
                end
              end
            end
          end

          ((mid_y + 1)...to_ty).each { |y| canvas[to_cx][y] = line_v if y < total_h }

          place_marker(canvas, rel, from_cx, from_by, to_cx, to_ty, "down", use_ascii, total_w, total_h)

        elsif to_p[:y] + to_p[:height] - 1 < from_p[:y]
          from_ty = from_p[:y]
          to_by = to_p[:y] + to_p[:height] - 1
          mid_y = to_by + (from_ty - to_by) / 2

          (mid_y...from_ty).each { |y| canvas[from_cx][y] = line_v if y >= 0 && y < total_h }

          if from_cx != to_cx
            lx = [from_cx, to_cx].min
            rx = [from_cx, to_cx].max
            (lx..rx).each { |x| canvas[x][mid_y] = line_h if x < total_w && mid_y >= 0 && mid_y < total_h }
            unless use_ascii
              if mid_y >= 0 && mid_y < total_h
                if from_cx < to_cx
                  canvas[from_cx][mid_y] = "┌"
                  canvas[to_cx][mid_y] = "┘"
                else
                  canvas[from_cx][mid_y] = "┐"
                  canvas[to_cx][mid_y] = "└"
                end
              end
            end
          end

          ((to_by + 1)...mid_y).each { |y| canvas[to_cx][y] = line_v if y >= 0 && y < total_h }

          place_marker_upward(canvas, rel, from_cx, from_p[:y], to_cx, to_by, use_ascii, total_w, total_h)

        else
          detour_y = [from_by, to_p[:y] + to_p[:height] - 1].max + 2
          Canvas.increase_size(canvas, total_w, detour_y + 1)

          ((from_by + 1)..detour_y).each { |y| canvas[from_cx][y] = line_v }
          lx = [from_cx, to_cx].min
          rx = [from_cx, to_cx].max
          (lx..rx).each { |x| canvas[x][detour_y] = line_h }
          (detour_y - 1).downto(to_p[:y] + to_p[:height]).each { |y| canvas[to_cx][y] = line_v }

          place_marker_same_level(canvas, rel, from_cx, from_by, to_cx, to_p, use_ascii, total_w, total_h)
        end

        if rel.label
          padded_label = " #{rel.label} "
          mid_x = (from_cx + to_cx) / 2
          mid_y = if from_by < to_ty
            (from_by + 1 + to_ty - 1) / 2
          elsif to_p[:y] + to_p[:height] - 1 < from_p[:y]
            to_by = to_p[:y] + to_p[:height] - 1
            (to_by + 1 + from_p[:y] - 1) / 2
          else
            [from_by, to_p[:y] + to_p[:height] - 1].max + 2
          end
          label_start = mid_x - padded_label.length / 2
          padded_label.each_char.with_index do |ch, i|
            lx = label_start + i
            canvas[lx][mid_y] = ch if lx >= 0 && lx < total_w && mid_y >= 0 && mid_y < total_h
          end
        end
      end

      Canvas.canvas_to_string(canvas)
    end

    def self.place_marker(canvas, rel, from_cx, from_by, to_cx, to_ty, dir, use_ascii, total_w, total_h)
      if rel.marker_at == "to"
        marker_char = get_marker_shape(rel.type, use_ascii, dir)
        my = to_ty - 1
        if my >= 0 && my < total_h
          mx = to_cx - marker_char.length / 2
          marker_char.each_char.with_index do |ch, i|
            canvas[mx + i][my] = ch if mx + i >= 0 && mx + i < total_w
          end
        end
      end
      if rel.marker_at == "from"
        marker_char = get_marker_shape(rel.type, use_ascii, dir)
        my = from_by + 1
        if my < total_h
          mx = from_cx - marker_char.length / 2
          marker_char.each_char.with_index do |ch, i|
            canvas[mx + i][my] = ch if mx + i >= 0 && mx + i < total_w
          end
        end
      end
    end

    def self.place_marker_upward(canvas, rel, from_cx, from_ty, to_cx, to_by, use_ascii, total_w, total_h)
      if rel.marker_at == "from"
        marker_char = get_marker_shape(rel.type, use_ascii, "up")
        my = from_ty - 1
        if my >= 0 && my < total_h
          mx = from_cx - marker_char.length / 2
          marker_char.each_char.with_index do |ch, i|
            canvas[mx + i][my] = ch if mx + i >= 0 && mx + i < total_w
          end
        end
      end
      if rel.marker_at == "to"
        is_hierarchical = %w[inheritance realization].include?(rel.type)
        marker_dir = is_hierarchical ? "down" : "up"
        marker_char = get_marker_shape(rel.type, use_ascii, marker_dir)
        my = to_by + 1
        if my < total_h
          mx = to_cx - marker_char.length / 2
          marker_char.each_char.with_index do |ch, i|
            canvas[mx + i][my] = ch if mx + i >= 0 && mx + i < total_w
          end
        end
      end
    end

    def self.place_marker_same_level(canvas, rel, from_cx, from_by, to_cx, to_p, use_ascii, total_w, total_h)
      if rel.marker_at == "from"
        marker_char = get_marker_shape(rel.type, use_ascii, "down")
        my = from_by + 1
        if my < total_h
          mx = from_cx - marker_char.length / 2
          marker_char.each_char.with_index do |ch, i|
            canvas[mx + i][my] = ch if mx + i >= 0 && mx + i < total_w
          end
        end
      end
      if rel.marker_at == "to"
        marker_char = get_marker_shape(rel.type, use_ascii, "up")
        my = to_p[:y] + to_p[:height]
        if my < total_h
          mx = to_cx - marker_char.length / 2
          marker_char.each_char.with_index do |ch, i|
            canvas[mx + i][my] = ch if mx + i >= 0 && mx + i < total_w
          end
        end
      end
    end

    private_class_method :format_member, :build_class_sections, :get_marker_shape,
      :place_marker, :place_marker_upward, :place_marker_same_level
  end
end
