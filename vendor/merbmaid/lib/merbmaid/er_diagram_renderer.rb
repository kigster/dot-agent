# frozen_string_literal: true

module Merbmaid
  module ErDiagramRenderer
    # -- Types --
    ErAttribute = Struct.new(:type, :name, :keys, :comment, keyword_init: true)
    ErEntity = Struct.new(:id, :label, :attributes, keyword_init: true)
    ErRelationship = Struct.new(:entity1, :entity2, :cardinality1, :cardinality2,
      :label, :identifying, keyword_init: true)
    ErDiagram = Struct.new(:entities, :relationships, keyword_init: true)

    # -- Parser --

    def self.parse_er_diagram(lines)
      diagram = ErDiagram.new(entities: [], relationships: [])
      entity_map = {}
      current_entity = nil

      (1...lines.length).each do |i|
        line = lines[i]

        if current_entity
          if line == "}"
            current_entity = nil
            next
          end

          attr = parse_attribute(line)
          current_entity.attributes.push(attr) if attr
          next
        end

        entity_block_match = line.match(/\A(\S+)\s*\{\z/)
        if entity_block_match
          id = entity_block_match[1]
          entity = ensure_entity(entity_map, id)
          current_entity = entity
          next
        end

        rel = parse_relationship_line(line)
        if rel
          ensure_entity(entity_map, rel.entity1)
          ensure_entity(entity_map, rel.entity2)
          diagram.relationships.push(rel)
          next
        end
      end

      diagram.entities = entity_map.values
      diagram
    end

    def self.ensure_entity(entity_map, id)
      entity_map[id] ||= ErEntity.new(id: id, label: id, attributes: [])
    end

    def self.parse_attribute(line)
      match = line.match(/\A(\S+)\s+(\S+)(?:\s+(.+))?\z/)
      return nil unless match

      type = match[1]
      name = match[2]
      rest = match[3]&.strip || ""

      keys = []
      comment = nil

      comment_match = rest.match(/"([^"]*)"/)
      comment = comment_match[1] if comment_match

      rest_without_comment = rest.gsub(/"[^"]*"/, "").strip
      rest_without_comment.split(/\s+/).each do |part|
        upper = part.upcase
        keys.push(upper) if %w[PK FK UK].include?(upper)
      end

      ErAttribute.new(type: type, name: name, keys: keys, comment: comment)
    end

    def self.parse_relationship_line(line)
      match = line.match(/\A(\S+)\s+([|o}{]+(?:--|\.\.)[|o}{]+)\s+(\S+)\s*:\s*(.+)\z/)
      return nil unless match

      entity1 = match[1]
      cardinality_str = match[2]
      entity2 = match[3]
      label = match[4].strip

      line_match = cardinality_str.match(/\A([|o}{]+)(--|\.\\.?)([|o}{]+)\z/)
      return nil unless line_match

      left_str = line_match[1]
      line_style = line_match[2]
      right_str = line_match[3]

      cardinality1 = parse_cardinality(left_str)
      cardinality2 = parse_cardinality(right_str)
      identifying = line_style == "--"

      return nil unless cardinality1 && cardinality2

      ErRelationship.new(
        entity1: entity1, entity2: entity2,
        cardinality1: cardinality1, cardinality2: cardinality2,
        label: label, identifying: identifying,
      )
    end

    def self.parse_cardinality(str)
      sorted = str.chars.sort.join

      case sorted
      when "||" then "one"
      when "o|" then "zero-one"
      when "|}", "{|" then "many"
      when "{o", "o{" then "zero-many"
      end
    end

    private_class_method :ensure_entity, :parse_attribute,
      :parse_relationship_line, :parse_cardinality

    # -- Renderer helpers --

    def self.format_attribute(attr)
      key_str = attr.keys.length > 0 ? attr.keys.join(",") + " " : "   "
      "#{key_str}#{attr.type} #{attr.name}"
    end

    def self.build_entity_sections(entity)
      header = [entity.label]
      attrs = entity.attributes.map { |a| format_attribute(a) }
      return [header] if attrs.empty?

      [header, attrs]
    end

    def self.get_crows_foot_chars(card, use_ascii)
      if use_ascii
        case card
        when "one" then "||"
        when "zero-one" then "o|"
        when "many" then "}|"
        when "zero-many" then "o{"
        end
      else
        case card
        when "one" then "║"
        when "zero-one" then "o║"
        when "many" then "╟"
        when "zero-many" then "o╟"
        end
      end
    end

    # -- Renderer --

    def self.render(text, config)
      lines = text.split("\n").map(&:strip).reject { |l| l.empty? || l.start_with?("%%") }
      diagram = parse_er_diagram(lines)

      return "" if diagram.entities.empty?

      use_ascii = config.use_ascii
      h_gap = 6
      v_gap = 4

      entity_sections = {}
      entity_box_w = {}
      entity_box_h = {}

      diagram.entities.each do |ent|
        sections = build_entity_sections(ent)
        entity_sections[ent.id] = sections

        max_text_w = 0
        sections.each { |s| s.each { |l| max_text_w = [max_text_w, l.length].max } }
        box_w = max_text_w + 4

        total_lines = 0
        sections.each { |s| total_lines += [s.length, 1].max }
        box_h = total_lines + (sections.length - 1) + 2

        entity_box_w[ent.id] = box_w
        entity_box_h[ent.id] = box_h
      end

      max_per_row = [2, Math.sqrt(diagram.entities.length).ceil].max

      placed = {}
      current_x = 0
      current_y = 0
      max_row_h = 0
      col_count = 0

      diagram.entities.each do |ent|
        w = entity_box_w[ent.id]
        h = entity_box_h[ent.id]

        if col_count >= max_per_row
          current_y += max_row_h + v_gap
          current_x = 0
          max_row_h = 0
          col_count = 0
        end

        placed[ent.id] = {
          entity: ent, sections: entity_sections[ent.id],
          x: current_x, y: current_y, width: w, height: h,
        }
        current_x += w + h_gap
        max_row_h = [max_row_h, h].max
        col_count += 1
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
        e1 = placed[rel.entity1]
        e2 = placed[rel.entity2]
        next unless e1 && e2

        line_h = rel.identifying ? h_ch : dash_h
        line_v = rel.identifying ? v_ch : dash_v

        e1_cx = e1[:x] + e1[:width] / 2
        e1_cy = e1[:y] + e1[:height] / 2
        e2_cx = e2[:x] + e2[:width] / 2
        e2_cy = e2[:y] + e2[:height] / 2

        same_row = (e1_cy - e2_cy).abs < [e1[:height], e2[:height]].max

        if same_row
          left, right = e1_cx < e2_cx ? [e1, e2] : [e2, e1]
          left_card, right_card = e1_cx < e2_cx ? [rel.cardinality1, rel.cardinality2] : [rel.cardinality2, rel.cardinality1]

          start_x = left[:x] + left[:width]
          end_x = right[:x] - 1
          line_y = left[:y] + left[:height] / 2

          (start_x..end_x).each { |x| canvas[x][line_y] = line_h if x < total_w }

          left_chars = get_crows_foot_chars(left_card, use_ascii)
          left_chars.each_char.with_index do |ch, i|
            mx = start_x + i
            canvas[mx][line_y] = ch if mx < total_w
          end

          right_chars = get_crows_foot_chars(right_card, use_ascii)
          right_chars.each_char.with_index do |ch, i|
            mx = end_x - right_chars.length + 1 + i
            canvas[mx][line_y] = ch if mx >= 0 && mx < total_w
          end

          if rel.label
            gap_mid = (start_x + end_x) / 2
            label_start = [start_x, gap_mid - rel.label.length / 2].max
            label_y = line_y - 1
            if label_y >= 0
              rel.label.each_char.with_index do |ch, i|
                lx = label_start + i
                canvas[lx][label_y] = ch if lx >= start_x && lx <= end_x && lx < total_w
              end
            end
          end
        else
          upper, lower = e1_cy < e2_cy ? [e1, e2] : [e2, e1]
          upper_card, lower_card = e1_cy < e2_cy ? [rel.cardinality1, rel.cardinality2] : [rel.cardinality2, rel.cardinality1]

          start_y = upper[:y] + upper[:height]
          end_y = lower[:y] - 1
          line_x = upper[:x] + upper[:width] / 2

          (start_y..end_y).each { |y| canvas[line_x][y] = line_v if y < total_h }

          lower_cx = lower[:x] + lower[:width] / 2
          if line_x != lower_cx
            mid_y = (start_y + end_y) / 2
            lx = [line_x, lower_cx].min
            rx = [line_x, lower_cx].max
            (lx..rx).each { |x| canvas[x][mid_y] = line_h if x < total_w && mid_y < total_h }
            ((mid_y + 1)..end_y).each { |y| canvas[lower_cx][y] = line_v if y < total_h }
          end

          upper_chars = get_crows_foot_chars(upper_card, use_ascii)
          if start_y < total_h
            upper_chars.each_char.with_index do |ch, i|
              mx = line_x - upper_chars.length / 2 + i
              canvas[mx][start_y] = ch if mx >= 0 && mx < total_w
            end
          end

          target_x = line_x != lower_cx ? lower_cx : line_x
          lower_chars = get_crows_foot_chars(lower_card, use_ascii)
          if end_y >= 0 && end_y < total_h
            lower_chars.each_char.with_index do |ch, i|
              mx = target_x - lower_chars.length / 2 + i
              canvas[mx][end_y] = ch if mx >= 0 && mx < total_w
            end
          end

          if rel.label
            mid_y = (start_y + end_y) / 2
            label_x = line_x + 2
            if mid_y >= 0
              rel.label.each_char.with_index do |ch, i|
                lx = label_x + i
                if lx >= 0
                  Canvas.increase_size(canvas, lx + 1, mid_y + 1)
                  canvas[lx][mid_y] = ch
                end
              end
            end
          end
        end
      end

      Canvas.canvas_to_string(canvas)
    end

    private_class_method :format_attribute, :build_entity_sections, :get_crows_foot_chars
  end
end
