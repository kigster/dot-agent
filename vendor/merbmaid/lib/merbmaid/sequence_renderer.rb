# frozen_string_literal: true

module Merbmaid
  module SequenceRenderer
    # -- Types --
    Actor = Struct.new(:id, :label, :type, keyword_init: true)
    Message = Struct.new(:from, :to, :label, :line_style, :arrow_head,
      :activate, :deactivate, keyword_init: true)
    Block = Struct.new(:type, :label, :start_index, :end_index, :dividers, keyword_init: true)
    Note = Struct.new(:actor_ids, :text, :position, :after_index, keyword_init: true)
    SequenceDiagram = Struct.new(:actors, :messages, :blocks, :notes, keyword_init: true)

    # -- Parser --

    def self.parse_sequence_diagram(lines)
      diagram = SequenceDiagram.new(actors: [], messages: [], blocks: [], notes: [])
      actor_ids = Set.new
      block_stack = []

      (1...lines.length).each do |i|
        line = lines[i]

        # Participant / Actor declaration
        actor_match = line.match(/\A(participant|actor)\s+(\S+?)(?:\s+as\s+(.+))?\z/)
        if actor_match
          id = actor_match[2]
          label = actor_match[3]&.strip || id
          unless actor_ids.include?(id)
            actor_ids.add(id)
            diagram.actors.push(Actor.new(id: id, label: label, type: actor_match[1]))
          end
          next
        end

        # Note
        note_match = line.match(/\ANote\s+(left of|right of|over)\s+([^:]+):\s*(.+)\z/i)
        if note_match
          pos_str = note_match[1].downcase
          actors_str = note_match[2].strip
          text = note_match[3].strip
          note_actor_ids = actors_str.split(",").map(&:strip)

          note_actor_ids.each { |aid| ensure_actor(diagram, actor_ids, aid) }

          position = case pos_str
            when "left of" then "left"
            when "right of" then "right"
            else "over"
          end

          diagram.notes.push(Note.new(
            actor_ids: note_actor_ids, text: text, position: position,
            after_index: diagram.messages.length - 1,
          ))
          next
        end

        # Block start
        block_match = line.match(/\A(loop|alt|opt|par|critical|break|rect)\s*(.*)\z/)
        if block_match
          label = block_match[2]&.strip || ""
          block_stack.push({
            type: block_match[1], label: label,
            start_index: diagram.messages.length, dividers: [],
          })
          next
        end

        # Block divider
        divider_match = line.match(/\A(else|and)\s*(.*)\z/)
        if divider_match && !block_stack.empty?
          label = divider_match[2]&.strip || ""
          block_stack.last[:dividers].push({ index: diagram.messages.length, label: label })
          next
        end

        # Block end
        if line == "end" && !block_stack.empty?
          completed = block_stack.pop
          diagram.blocks.push(Block.new(
            type: completed[:type], label: completed[:label],
            start_index: completed[:start_index],
            end_index: [diagram.messages.length - 1, completed[:start_index]].max,
            dividers: completed[:dividers],
          ))
          next
        end

        # Message (primary regex)
        msg_match = line.match(/\A(\S+?)\s*(--?>?>|--?[)x]|--?>>|--?>)\s*([+-]?)(\S+?)\s*:\s*(.+)\z/)
        if msg_match
          parse_message(diagram, actor_ids, msg_match)
          next
        end

        # Simplified message format (fallback)
        simple_match = line.match(/\A(\S+?)\s*(->>|-->>|-\)|--\)|-x|--x|->|-->)\s*([+-]?)(\S+?)\s*:\s*(.+)\z/)
        if simple_match
          parse_message(diagram, actor_ids, simple_match)
          next
        end
      end

      diagram
    end

    def self.ensure_actor(diagram, actor_ids, id)
      unless actor_ids.include?(id)
        actor_ids.add(id)
        diagram.actors.push(Actor.new(id: id, label: id, type: "participant"))
      end
    end

    def self.parse_message(diagram, actor_ids, match)
      from = match[1]
      arrow = match[2]
      activation_mark = match[3]
      to = match[4]
      label = match[5].strip

      ensure_actor(diagram, actor_ids, from)
      ensure_actor(diagram, actor_ids, to)

      line_style = arrow.start_with?("--") ? "dashed" : "solid"
      arrow_head = (arrow.include?(">>") || arrow.include?("x")) ? "filled" : "open"

      msg = Message.new(
        from: from, to: to, label: label,
        line_style: line_style, arrow_head: arrow_head,
      )
      msg.activate = true if activation_mark == "+"
      msg.deactivate = true if activation_mark == "-"

      diagram.messages.push(msg)
    end

    private_class_method :ensure_actor, :parse_message

    # -- Renderer --

    def self.render(text, config)
      lines = text.split("\n").map(&:strip).reject { |l| l.empty? || l.start_with?("%%") }
      diagram = parse_sequence_diagram(lines)

      return "" if diagram.actors.empty?

      use_ascii = config.use_ascii

      h_ch = use_ascii ? "-" : "─"
      v_ch = use_ascii ? "|" : "│"
      tl = use_ascii ? "+" : "┌"
      tr = use_ascii ? "+" : "┐"
      bl = use_ascii ? "+" : "└"
      br = use_ascii ? "+" : "┘"
      jt = use_ascii ? "+" : "┬"
      jb = use_ascii ? "+" : "┴"
      jl = use_ascii ? "+" : "├"
      jr = use_ascii ? "+" : "┤"

      actor_idx = {}
      diagram.actors.each_with_index { |a, i| actor_idx[a.id] = i }

      box_pad = 1
      actor_box_widths = diagram.actors.map { |a| a.label.length + 2 * box_pad + 2 }
      half_box = actor_box_widths.map { |w| (w + 1) / 2 }
      actor_box_h = 3

      adj_max_width = Array.new([diagram.actors.length - 1, 0].max, 0)
      diagram.messages.each do |msg|
        fi = actor_idx[msg.from]
        ti = actor_idx[msg.to]
        next if fi == ti

        lo = [fi, ti].min
        hi = [fi, ti].max
        needed = msg.label.length + 4
        num_gaps = hi - lo
        per_gap = (needed + num_gaps - 1) / num_gaps
        (lo...hi).each { |g| adj_max_width[g] = [adj_max_width[g], per_gap].max }
      end

      ll_x = [half_box[0]]
      (1...diagram.actors.length).each do |i|
        gap = [half_box[i - 1] + half_box[i] + 2, adj_max_width[i - 1] + 2, 10].max
        ll_x[i] = ll_x[i - 1] + gap
      end

      msg_arrow_y = []
      msg_label_y = []
      block_start_y = {}
      block_end_y = {}
      div_y_map = {}
      note_positions = []

      cur_y = actor_box_h

      diagram.messages.each_with_index do |msg, m|
        diagram.blocks.each_with_index do |block, b|
          if block.start_index == m
            cur_y += 2
            block_start_y[b] = cur_y - 1
          end
        end

        diagram.blocks.each_with_index do |block, b|
          block.dividers.each_with_index do |div, d|
            if div[:index] == m
              cur_y += 1
              div_y_map["#{b}:#{d}"] = cur_y
              cur_y += 1
            end
          end
        end

        cur_y += 1

        is_self = msg.from == msg.to
        if is_self
          msg_label_y[m] = cur_y + 1
          msg_arrow_y[m] = cur_y
          cur_y += 3
        else
          msg_label_y[m] = cur_y
          msg_arrow_y[m] = cur_y + 1
          cur_y += 2
        end

        diagram.notes.each do |note|
          if note.after_index == m
            cur_y += 1
            n_lines = note.text.split("\\n")
            n_width = n_lines.map(&:length).max + 4
            n_height = n_lines.length + 2

            a_idx = actor_idx[note.actor_ids[0]] || 0
            nx = case note.position
              when "left" then ll_x[a_idx] - n_width - 1
              when "right" then ll_x[a_idx] + 2
              else
                if note.actor_ids.length >= 2
                  a_idx2 = actor_idx[note.actor_ids[1]] || a_idx
                  (ll_x[a_idx] + ll_x[a_idx2]) / 2 - n_width / 2
                else
                  ll_x[a_idx] - n_width / 2
                end
            end
            nx = [0, nx].max

            note_positions.push({ x: nx, y: cur_y, width: n_width, height: n_height, lines: n_lines })
            cur_y += n_height
          end
        end

        diagram.blocks.each_with_index do |block, b|
          if block.end_index == m
            cur_y += 1
            block_end_y[b] = cur_y
            cur_y += 1
          end
        end
      end

      cur_y += 1
      footer_y = cur_y
      total_h = footer_y + actor_box_h

      last_ll = ll_x[-1] || 0
      last_half = half_box[-1] || 0
      total_w = last_ll + last_half + 2

      diagram.messages.each_with_index do |msg, m|
        if msg.from == msg.to
          fi = actor_idx[msg.from]
          self_right = ll_x[fi] + 6 + 2 + msg.label.length
          total_w = [total_w, self_right + 1].max
        end
      end
      note_positions.each do |np|
        total_w = [total_w, np[:x] + np[:width] + 1].max
      end

      canvas = Canvas.mk_canvas(total_w, total_h - 1)

      draw_actor_box = ->(cx, top_y, label) do
        w = label.length + 2 * box_pad + 2
        left = cx - w / 2
        canvas[left][top_y] = tl
        (1...(w - 1)).each { |x| canvas[left + x][top_y] = h_ch }
        canvas[left + w - 1][top_y] = tr
        canvas[left][top_y + 1] = v_ch
        canvas[left + w - 1][top_y + 1] = v_ch
        ls = left + 1 + box_pad
        label.each_char.with_index { |ch, i| canvas[ls + i][top_y + 1] = ch }
        canvas[left][top_y + 2] = bl
        (1...(w - 1)).each { |x| canvas[left + x][top_y + 2] = h_ch }
        canvas[left + w - 1][top_y + 2] = br
      end

      # Draw lifelines
      diagram.actors.each_with_index do |_, i|
        x = ll_x[i]
        (actor_box_h..footer_y).each { |y| canvas[x][y] = v_ch }
      end

      # Draw actor boxes (header + footer)
      diagram.actors.each_with_index do |actor, i|
        draw_actor_box.call(ll_x[i], 0, actor.label)
        draw_actor_box.call(ll_x[i], footer_y, actor.label)

        unless use_ascii
          canvas[ll_x[i]][actor_box_h - 1] = jt
          canvas[ll_x[i]][footer_y] = jb
        end
      end

      # Draw messages
      diagram.messages.each_with_index do |msg, m|
        fi = actor_idx[msg.from]
        ti = actor_idx[msg.to]
        from_x = ll_x[fi]
        to_x = ll_x[ti]
        is_self = fi == ti
        is_dashed = msg.line_style == "dashed"
        is_filled = msg.arrow_head == "filled"

        line_char = is_dashed ? (use_ascii ? "." : "╌") : h_ch

        if is_self
          y0 = msg_arrow_y[m]
          loop_w = 4

          canvas[from_x][y0] = jl
          ((from_x + 1)...(from_x + loop_w)).each { |x| canvas[x][y0] = line_char }
          canvas[from_x + loop_w][y0] = use_ascii ? "+" : "┐"

          canvas[from_x + loop_w][y0 + 1] = v_ch
          label_x = from_x + loop_w + 2
          msg.label.each_char.with_index do |ch, i|
            canvas[label_x + i][y0 + 1] = ch if label_x + i < total_w
          end

          arrow_char = is_filled ? (use_ascii ? "<" : "◀") : (use_ascii ? "<" : "◁")
          canvas[from_x][y0 + 2] = arrow_char
          ((from_x + 1)...(from_x + loop_w)).each { |x| canvas[x][y0 + 2] = line_char }
          canvas[from_x + loop_w][y0 + 2] = use_ascii ? "+" : "┘"
        else
          label_y = msg_label_y[m]
          arrow_y = msg_arrow_y[m]
          left_to_right = from_x < to_x

          mid_x = (from_x + to_x) / 2
          label_start = mid_x - msg.label.length / 2
          msg.label.each_char.with_index do |ch, i|
            lx = label_start + i
            canvas[lx][label_y] = ch if lx >= 0 && lx < total_w
          end

          if left_to_right
            ((from_x + 1)...to_x).each { |x| canvas[x][arrow_y] = line_char }
            ah = is_filled ? (use_ascii ? ">" : "▶") : (use_ascii ? ">" : "▷")
            canvas[to_x][arrow_y] = ah
          else
            ((to_x + 1)...from_x).each { |x| canvas[x][arrow_y] = line_char }
            ah = is_filled ? (use_ascii ? "<" : "◀") : (use_ascii ? "<" : "◁")
            canvas[to_x][arrow_y] = ah
          end
        end
      end

      # Draw blocks
      diagram.blocks.each_with_index do |block, b|
        top_y = block_start_y[b]
        bot_y = block_end_y[b]
        next unless top_y && bot_y

        min_lx = total_w
        max_lx = 0
        (block.start_index..block.end_index).each do |m_idx|
          next if m_idx >= diagram.messages.length

          msg = diagram.messages[m_idx]
          f = actor_idx[msg.from] || 0
          t = actor_idx[msg.to] || 0
          min_lx = [min_lx, ll_x[[f, t].min]].min
          max_lx = [max_lx, ll_x[[f, t].max]].max
        end

        b_left = [0, min_lx - 4].max
        b_right = [total_w - 1, max_lx + 4].min

        canvas[b_left][top_y] = tl
        ((b_left + 1)...b_right).each { |x| canvas[x][top_y] = h_ch }
        canvas[b_right][top_y] = tr

        hdr_label = block.label && !block.label.empty? ? "#{block.type} [#{block.label}]" : block.type
        hdr_label.each_char.with_index do |ch, i|
          break if b_left + 1 + i >= b_right

          canvas[b_left + 1 + i][top_y] = ch
        end

        canvas[b_left][bot_y] = bl
        ((b_left + 1)...b_right).each { |x| canvas[x][bot_y] = h_ch }
        canvas[b_right][bot_y] = br

        ((top_y + 1)...bot_y).each do |y|
          canvas[b_left][y] = v_ch
          canvas[b_right][y] = v_ch
        end

        block.dividers.each_with_index do |div, d|
          d_y = div_y_map["#{b}:#{d}"]
          next unless d_y

          dash_char = use_ascii ? "-" : "╌"
          canvas[b_left][d_y] = jl
          ((b_left + 1)...b_right).each { |x| canvas[x][d_y] = dash_char }
          canvas[b_right][d_y] = jr

          d_label = div[:label]
          if d_label && !d_label.empty?
            d_str = "[#{d_label}]"
            d_str.each_char.with_index do |ch, i|
              break if b_left + 1 + i >= b_right

              canvas[b_left + 1 + i][d_y] = ch
            end
          end
        end
      end

      # Draw notes
      note_positions.each do |np|
        Canvas.increase_size(canvas, np[:x] + np[:width], np[:y] + np[:height])
        canvas[np[:x]][np[:y]] = tl
        (1...(np[:width] - 1)).each { |x| canvas[np[:x] + x][np[:y]] = h_ch }
        canvas[np[:x] + np[:width] - 1][np[:y]] = tr

        np[:lines].each_with_index do |line, l|
          ly = np[:y] + 1 + l
          canvas[np[:x]][ly] = v_ch
          canvas[np[:x] + np[:width] - 1][ly] = v_ch
          line.each_char.with_index { |ch, i| canvas[np[:x] + 2 + i][ly] = ch }
        end

        by = np[:y] + np[:height] - 1
        canvas[np[:x]][by] = bl
        (1...(np[:width] - 1)).each { |x| canvas[np[:x] + x][by] = h_ch }
        canvas[np[:x] + np[:width] - 1][by] = br
      end

      Canvas.canvas_to_string(canvas)
    end
  end
end
