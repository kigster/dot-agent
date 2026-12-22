# frozen_string_literal: true

require "prism"

# Reads the library's sources and reports every place that could print around
# `MaskedStream`, which masks the passwords in URLs. During a run `$stdout`,
# `$stderr` and the streams a command is given are all masked, so what is left
# is code that takes the real ones: the constants, another stream put in the
# globals, the object behind the mask, or a call that reaches the
# descriptor. It parses with Prism, so a comment or a string is no offence.
module OutputGuard
  # @return [Array<Symbol>] constants that name the process's real streams
  STREAMS = %i[STDOUT STDERR].freeze

  # @return [Array<Symbol>] globals only the launcher may point elsewhere
  GLOBALS = %i[$stdout $stderr $>].freeze

  # @return [Array<Symbol>] calls that hand out, replace or write to a stream's descriptor, or write a character at a time or unmasked
  CALLS = %i[to_io reopen putc pwrite copy_stream sysopen for_fd write_verbatim].freeze

  # Finds them in one file.
  class Visitor < Prism::Visitor
    # @return [Array<String>] `line: code`
    attr_reader :offences

    def initialize
      @offences = []
      super
    end

    # @param node [Prism::ConstantReadNode]
    # @return [void]
    def visit_constant_read_node(node)
      report(node) if STREAMS.include?(node.name)
      super
    end

    # @param node [Prism::ConstantPathNode]
    # @return [void]
    def visit_constant_path_node(node)
      report(node) if STREAMS.include?(node.name)
      super
    end

    # @param node [Prism::GlobalVariableWriteNode]
    # @return [void]
    def visit_global_variable_write_node(node)
      report(node) if GLOBALS.include?(node.name)
      super
    end

    # @param node [Prism::GlobalVariableTargetNode]
    # @return [void]
    def visit_global_variable_target_node(node)
      report(node) if GLOBALS.include?(node.name)
      super
    end

    # @param node [Prism::CallNode]
    # @return [void]
    def visit_call_node(node)
      report(node) if CALLS.include?(node.name) || (node.name == :__getobj__ && node.receiver)
      super
    end

    private

    # @param node [Prism::Node]
    # @return [void]
    def report(node) = offences << "#{node.location.start_line}: #{node.slice.lines.first.strip}"
  end

  module_function

  # @param source [String] Ruby code
  # @return [Array<String>] `line: code` for each place
  def offences(source)
    Visitor.new.tap { Prism.parse(source).value.accept(it) }.offences
  end
end
