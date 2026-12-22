# frozen_string_literal: true

module Merbmaid
  module Converter
    # Convert a parsed MermaidGraph into an AsciiGraph ready for grid layout.
    def self.convert_to_ascii_graph(parsed, config)
      node_map = {}
      index = 0

      parsed.nodes.each do |id, m_node|
        ascii_node = AsciiNode.new(
          name: id,
          display_label: m_node.label,
          index: index,
          grid_coord: nil,
          drawing_coord: nil,
          drawing: nil,
          drawn: false,
          style_class_name: "",
          style_class: EMPTY_STYLE,
        )
        node_map[id] = ascii_node
        index += 1
      end

      nodes = node_map.values

      edges = []
      parsed.edges.each do |m_edge|
        from = node_map[m_edge.source]
        to = node_map[m_edge.target]
        next unless from && to

        edges.push(AsciiEdge.new(
          from: from,
          to: to,
          text: m_edge.label || "",
          path: [],
          label_line: [],
          start_dir: Direction.new(0, 0),
          end_dir: Direction.new(0, 0),
        ))
      end

      subgraphs = []
      parsed.subgraphs.each do |m_sg|
        convert_subgraph(m_sg, nil, node_map, subgraphs)
      end

      deduplicate_subgraph_nodes(parsed.subgraphs, subgraphs, node_map, parsed)

      parsed.class_assignments.each do |node_id, class_name|
        node = node_map[node_id]
        class_def = parsed.class_defs[class_name]
        if node && class_def
          node.style_class_name = class_name
          node.style_class = AsciiStyleClass.new(name: class_name, styles: class_def)
        end
      end

      AsciiGraph.new(
        nodes: nodes,
        edges: edges,
        canvas: Canvas.mk_canvas(0, 0),
        grid: {},
        column_width: {},
        row_height: {},
        subgraphs: subgraphs,
        config: config,
        offset_x: 0,
        offset_y: 0,
      )
    end

    def self.convert_subgraph(m_sg, parent, node_map, all_subgraphs)
      sg = AsciiSubgraph.new(
        name: m_sg.label,
        nodes: [],
        parent: parent,
        children: [],
        min_x: 0, min_y: 0, max_x: 0, max_y: 0,
      )

      m_sg.node_ids.each do |node_id|
        node = node_map[node_id]
        sg.nodes.push(node) if node
      end

      all_subgraphs.push(sg)

      m_sg.children.each do |child_m_sg|
        child = convert_subgraph(child_m_sg, sg, node_map, all_subgraphs)
        sg.children.push(child)

        child.nodes.each do |child_node|
          sg.nodes.push(child_node) unless sg.nodes.include?(child_node)
        end
      end

      sg
    end

    def self.deduplicate_subgraph_nodes(mermaid_subgraphs, ascii_subgraphs, node_map, parsed)
      sg_map = {}
      build_sg_map(mermaid_subgraphs, ascii_subgraphs, sg_map)

      node_owner = {}

      claim_nodes = ->(m_sg) do
        ascii_sg = sg_map[m_sg]
        return unless ascii_sg

        m_sg.children.each { |child| claim_nodes.call(child) }

        m_sg.node_ids.each do |node_id|
          node_owner[node_id] = ascii_sg unless node_owner.key?(node_id)
        end
      end

      mermaid_subgraphs.each { |m_sg| claim_nodes.call(m_sg) }

      ascii_subgraphs.each do |ascii_sg|
        ascii_sg.nodes = ascii_sg.nodes.select do |node|
          node_id = node_map.key(node)
          next false unless node_id

          owner = node_owner[node_id]
          next true unless owner

          ancestor_or_self?(ascii_sg, owner)
        end
      end
    end

    def self.ancestor_or_self?(candidate, target)
      current = target
      while current
        return true if current.equal?(candidate)

        current = current.parent
      end
      false
    end

    def self.build_sg_map(m_sgs, a_sgs, result)
      flat_mermaid = []
      flatten = ->(sgs) do
        sgs.each do |sg|
          flat_mermaid.push(sg)
          flatten.call(sg.children)
        end
      end
      flatten.call(m_sgs)

      flat_mermaid.each_with_index do |m_sg, i|
        break if i >= a_sgs.length

        result[m_sg] = a_sgs[i]
      end
    end

    private_class_method :convert_subgraph, :deduplicate_subgraph_nodes,
      :ancestor_or_self?, :build_sg_map
  end
end
