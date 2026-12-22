# frozen_string_literal: true

module Dot
  module Agent
    # What YAML can hold and JSON cannot: `.inf`, `-.inf` and `.nan`, bytes
    # that are no text (`!!binary`), and keys that are not strings. The configuration is judged by a JSON schema, and
    # an agent reads its hooks as JSON.
    module JsonValue
      module_function

      # @param node [Object] a document, or a part of it
      # @param pointer [String] where node sits, as a JSON pointer
      # @return [Array<String>] one line per thing in it JSON cannot express
      def faults(node, pointer = "")
        case node
        when Hash then node.flat_map { |key, value| key_faults(key, pointer) + faults(value, "#{pointer}/#{key.to_s.gsub("~", "~0").gsub("/", "~1")}") }
        when Array then node.each_with_index.flat_map { |value, index| faults(value, "#{pointer}/#{index}") }
        when Float then node.finite? ? [] : ["#{place(pointer)} #{node} is not a JSON number"]
        when String then text?(node) ? [] : ["#{place(pointer)} #{node.inspect} is not text"]
        else []
        end
      end

      # @param string [String]
      # @return [Boolean]
      def text?(string) = string.ascii_only? || (string.encoding == Encoding::UTF_8 && string.valid_encoding?)

      # @param key [Object]
      # @param pointer [String]
      # @return [Array<String>]
      def key_faults(key, pointer)
        return ["#{place(pointer)} the key #{key.inspect} is not a string; quote it"] unless key.is_a?(String)

        text?(key) ? [] : ["#{place(pointer)} the key #{key.inspect} is not text"]
      end

      # @param pointer [String]
      # @return [String] `/` for the document itself
      def place(pointer) = pointer.empty? ? "/" : pointer
    end
  end
end
