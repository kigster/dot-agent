# frozen_string_literal: true

module Merbmaid
  module Parser
    # Parse Mermaid text into a logical graph structure.
    # Auto-detects diagram type (flowchart or state diagram).
    def self.parse_mermaid(text)
      lines = text.split(/[\n;]/).map(&:strip).reject { |l| l.empty? || l.start_with?("%%") }

      raise "Empty mermaid diagram" if lines.empty?

      header = lines[0]

      if header.match?(/\AstateDiagram(-v2)?\s*\z/i)
        return parse_state_diagram(lines)
      end

      parse_flowchart(lines)
    end

    # -- Flowchart parser --

    def self.parse_flowchart(lines)
      header_match = lines[0].match(/\A(?:graph|flowchart)\s+(TD|TB|LR|BT|RL)\s*\z/i)
      unless header_match
        raise "Invalid mermaid header: \"#{lines[0]}\". Expected \"graph TD\", \"flowchart LR\", \"stateDiagram-v2\", etc."
      end

      direction = header_match[1].upcase

      graph = MermaidGraph.new(
        direction: direction,
        nodes: {},
        edges: [],
        subgraphs: [],
        class_defs: {},
        class_assignments: {},
        node_styles: {},
      )

      subgraph_stack = []

      (1...lines.length).each do |i|
        line = lines[i]

        # classDef
        class_def_match = line.match(/\AclassDef\s+(\w+)\s+(.+)\z/)
        if class_def_match
          name = class_def_match[1]
          props = parse_style_props(class_def_match[2])
          graph.class_defs[name] = props
          next
        end

        # class assignment
        class_assign_match = line.match(/\Aclass\s+([\w,\-]+)\s+(\w+)\z/)
        if class_assign_match
          node_ids = class_assign_match[1].split(",").map(&:strip)
          class_name = class_assign_match[2]
          node_ids.each { |id| graph.class_assignments[id] = class_name }
          next
        end

        # style statement
        style_match = line.match(/\Astyle\s+([\w,\-]+)\s+(.+)\z/)
        if style_match
          node_ids = style_match[1].split(",").map(&:strip)
          props = parse_style_props(style_match[2])
          node_ids.each do |id|
            graph.node_styles[id] = (graph.node_styles[id] || {}).merge(props)
          end
          next
        end

        # direction override inside subgraph
        dir_match = line.match(/\Adirection\s+(TD|TB|LR|BT|RL)\s*\z/i)
        if dir_match && !subgraph_stack.empty?
          subgraph_stack.last.direction = dir_match[1].upcase
          next
        end

        # subgraph start
        subgraph_match = line.match(/\Asubgraph\s+(.+)\z/)
        if subgraph_match
          rest = subgraph_match[1].strip
          bracket_match = rest.match(/\A([\w\-]+)\s*\[(.+)\]\z/)
          if bracket_match
            id = bracket_match[1]
            label = bracket_match[2]
          else
            label = rest
            id = rest.gsub(/\s+/, "_").gsub(/[^\w]/, "")
          end
          sg = MermaidSubgraph.new(id: id, label: label, node_ids: [], children: [])
          subgraph_stack.push(sg)
          next
        end

        # subgraph end
        if line == "end"
          completed = subgraph_stack.pop
          if completed
            if subgraph_stack.empty?
              graph.subgraphs.push(completed)
            else
              subgraph_stack.last.children.push(completed)
            end
          end
          next
        end

        # Edge/node definitions
        parse_edge_line(line, graph, subgraph_stack)
      end

      graph
    end

    # -- State diagram parser --

    def self.parse_state_diagram(lines)
      graph = MermaidGraph.new(
        direction: "TD",
        nodes: {},
        edges: [],
        subgraphs: [],
        class_defs: {},
        class_assignments: {},
        node_styles: {},
      )

      composite_stack = []
      start_count = 0
      end_count = 0

      (1...lines.length).each do |i|
        line = lines[i]

        # direction override
        dir_match = line.match(/\Adirection\s+(TD|TB|LR|BT|RL)\s*\z/i)
        if dir_match
          if composite_stack.empty?
            graph.direction = dir_match[1].upcase
          else
            composite_stack.last.direction = dir_match[1].upcase
          end
          next
        end

        # composite state start
        composite_match = line.match(/\Astate\s+(?:"([^"]+)"\s+as\s+)?(\w+)\s*\{\z/)
        if composite_match
          label = composite_match[1] || composite_match[2]
          id = composite_match[2]
          sg = MermaidSubgraph.new(id: id, label: label, node_ids: [], children: [])
          composite_stack.push(sg)
          next
        end

        # composite state end
        if line == "}"
          completed = composite_stack.pop
          if completed
            if composite_stack.empty?
              graph.subgraphs.push(completed)
            else
              composite_stack.last.children.push(completed)
            end
          end
          next
        end

        # state alias
        state_alias_match = line.match(/\Astate\s+"([^"]+)"\s+as\s+(\w+)\s*\z/)
        if state_alias_match
          label = state_alias_match[1]
          id = state_alias_match[2]
          register_state_node(graph, composite_stack,
            MermaidNode.new(id: id, label: label, shape: "rounded"))
          next
        end

        # transition
        transition_match = line.match(/\A(\[\*\]|[\w\-]+)\s*(-->)\s*(\[\*\]|[\w\-]+)(?:\s*:\s*(.+))?\z/)
        if transition_match
          source_id = transition_match[1]
          target_id = transition_match[3]
          edge_label = transition_match[4]&.strip
          edge_label = nil if edge_label&.empty?

          if source_id == "[*]"
            start_count += 1
            source_id = "_start#{start_count > 1 ? start_count : ""}"
            register_state_node(graph, composite_stack,
              MermaidNode.new(id: source_id, label: "", shape: "state-start"))
          else
            ensure_state_node(graph, composite_stack, source_id)
          end

          if target_id == "[*]"
            end_count += 1
            target_id = "_end#{end_count > 1 ? end_count : ""}"
            register_state_node(graph, composite_stack,
              MermaidNode.new(id: target_id, label: "", shape: "state-end"))
          else
            ensure_state_node(graph, composite_stack, target_id)
          end

          graph.edges.push(MermaidEdge.new(
            source: source_id,
            target: target_id,
            label: edge_label,
            style: "solid",
            has_arrow_start: false,
            has_arrow_end: true,
          ))
          next
        end

        # state description
        state_desc_match = line.match(/\A([\w\-]+)\s*:\s*(.+)\z/)
        if state_desc_match
          id = state_desc_match[1]
          label = state_desc_match[2].strip
          register_state_node(graph, composite_stack,
            MermaidNode.new(id: id, label: label, shape: "rounded"))
          next
        end
      end

      graph
    end

    def self.register_state_node(graph, composite_stack, node)
      unless graph.nodes.key?(node.id)
        graph.nodes[node.id] = node
      end
      unless composite_stack.empty?
        current = composite_stack.last
        current.node_ids.push(node.id) unless current.node_ids.include?(node.id)
      end
    end

    def self.ensure_state_node(graph, composite_stack, id)
      unless graph.nodes.key?(id)
        register_state_node(graph, composite_stack,
          MermaidNode.new(id: id, label: id, shape: "rounded"))
      else
        unless composite_stack.empty?
          current = composite_stack.last
          current.node_ids.push(id) unless current.node_ids.include?(id)
        end
      end
    end

    # -- Shared utilities --

    def self.parse_style_props(props_str)
      props = {}
      props_str.split(",").each do |pair|
        colon_idx = pair.index(":")
        next unless colon_idx && colon_idx > 0

        key = pair[0...colon_idx].strip
        val = pair[(colon_idx + 1)..].strip
        props[key] = val if !key.empty? && !val.empty?
      end
      props
    end

    # Arrow regex -- matches all arrow operators with optional labels.
    ARROW_REGEX = /\A(<)?(-->|-.->|==>|---|-\.-|===)(?:\|([^|]*)\|)?/

    # Node shape patterns -- ordered from most specific delimiters to least.
    NODE_PATTERNS = [
      { regex: /\A([\w\-]+)\(\(\((.+?)\)\)\)/, shape: "doublecircle" },
      { regex: /\A([\w\-]+)\(\[(.+?)\]\)/,     shape: "stadium" },
      { regex: /\A([\w\-]+)\(\((.+?)\)\)/,     shape: "circle" },
      { regex: /\A([\w\-]+)\[\[(.+?)\]\]/,     shape: "subroutine" },
      { regex: /\A([\w\-]+)\[\((.+?)\)\]/,     shape: "cylinder" },
      { regex: %r{\A([\w\-]+)\[/(.+?)\\\]},    shape: "trapezoid" },
      { regex: %r{\A([\w\-]+)\[\\(.+?)/\]},    shape: "trapezoid-alt" },
      { regex: /\A([\w\-]+)>(.+?)\]/,          shape: "asymmetric" },
      { regex: /\A([\w\-]+)\{\{(.+?)\}\}/,     shape: "hexagon" },
      { regex: /\A([\w\-]+)\[(.+?)\]/,         shape: "rectangle" },
      { regex: /\A([\w\-]+)\((.+?)\)/,         shape: "rounded" },
      { regex: /\A([\w\-]+)\{(.+?)\}/,         shape: "diamond" },
    ].freeze

    BARE_NODE_REGEX = /\A([\w\-]+)/
    CLASS_SHORTHAND_REGEX = /\A:::([\w][\w\-]*)/

    def self.parse_edge_line(line, graph, subgraph_stack)
      remaining = line.strip

      first_group = consume_node_group(remaining, graph, subgraph_stack)
      return unless first_group && !first_group[:ids].empty?

      remaining = first_group[:remaining].strip
      prev_group_ids = first_group[:ids]

      while remaining.length > 0
        arrow_match = remaining.match(ARROW_REGEX)
        break unless arrow_match

        has_arrow_start = !arrow_match[1].nil?
        arrow_op = arrow_match[2]
        edge_label = arrow_match[3]&.strip
        edge_label = nil if edge_label&.empty?
        remaining = remaining[arrow_match[0].length..].strip

        style = arrow_style_from_op(arrow_op)
        has_arrow_end = arrow_op.end_with?(">")

        next_group = consume_node_group(remaining, graph, subgraph_stack)
        break unless next_group && !next_group[:ids].empty?

        remaining = next_group[:remaining].strip

        prev_group_ids.each do |source_id|
          next_group[:ids].each do |target_id|
            graph.edges.push(MermaidEdge.new(
              source: source_id,
              target: target_id,
              label: edge_label,
              style: style,
              has_arrow_start: has_arrow_start,
              has_arrow_end: has_arrow_end,
            ))
          end
        end

        prev_group_ids = next_group[:ids]
      end
    end

    def self.consume_node_group(text, graph, subgraph_stack)
      first = consume_node(text, graph, subgraph_stack)
      return nil unless first

      ids = [first[:id]]
      remaining = first[:remaining].strip

      while remaining.start_with?("&")
        remaining = remaining[1..].strip
        nxt = consume_node(remaining, graph, subgraph_stack)
        break unless nxt

        ids.push(nxt[:id])
        remaining = nxt[:remaining].strip
      end

      { ids: ids, remaining: remaining }
    end

    def self.consume_node(text, graph, subgraph_stack)
      id = nil
      remaining = text

      NODE_PATTERNS.each do |pattern|
        match = text.match(pattern[:regex])
        if match
          id = match[1]
          label = match[2]
          register_node(graph, subgraph_stack,
            MermaidNode.new(id: id, label: label, shape: pattern[:shape]))
          remaining = text[match[0].length..]
          break
        end
      end

      if id.nil?
        bare_match = text.match(BARE_NODE_REGEX)
        if bare_match
          id = bare_match[1]
          unless graph.nodes.key?(id)
            register_node(graph, subgraph_stack,
              MermaidNode.new(id: id, label: id, shape: "rectangle"))
          else
            track_in_subgraph(subgraph_stack, id)
          end
          remaining = text[bare_match[0].length..]
        end
      end

      return nil if id.nil?

      class_match = remaining.match(CLASS_SHORTHAND_REGEX)
      if class_match
        graph.class_assignments[id] = class_match[1]
        remaining = remaining[class_match[0].length..]
      end

      { id: id, remaining: remaining }
    end

    def self.register_node(graph, subgraph_stack, node)
      unless graph.nodes.key?(node.id)
        graph.nodes[node.id] = node
      end
      track_in_subgraph(subgraph_stack, node.id)
    end

    def self.track_in_subgraph(subgraph_stack, node_id)
      unless subgraph_stack.empty?
        current = subgraph_stack.last
        current.node_ids.push(node_id) unless current.node_ids.include?(node_id)
      end
    end

    def self.arrow_style_from_op(op)
      case op
      when "-.->", "-.-" then "dotted"
      when "==>", "===" then "thick"
      else "solid"
      end
    end

    private_class_method :parse_flowchart, :parse_state_diagram,
      :register_state_node, :ensure_state_node,
      :parse_style_props, :parse_edge_line, :consume_node_group,
      :consume_node, :register_node, :track_in_subgraph, :arrow_style_from_op
  end
end
