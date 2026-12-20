# frozen_string_literal: true

require "prism"

# Reads spec sources and reports every place a spec runs git without going
# through `HermeticGit`. It parses with Prism instead of matching lines, so a
# command is found however it is written: one string or many, split across
# lines, behind `%x` or a backtick, through a path, or on a line that also
# mentions something harmless.
#
# Three things are reported:
#
# - a process call (`system`, `spawn`, `exec`, `Open3.*`, `IO.popen`, `%x`,
#   backticks) whose command is a literal `git`, `/usr/bin/git`, `git commit …`
#   or a `sh -c` script that starts with git. The one exception is `git
#   ls-files`, which only reads the repository under test, as the gemspec does;
# - a process call that reaches git through an expression (`ProfileRepository::GIT`)
#   and runs a subcommand that writes history or configuration, without the
#   hermetic environment;
# - a call to a git wrapper that is not known to delegate to `HermeticGit`,
#   with such a subcommand among its arguments.
#
# Read-only subcommands through a wrapper are allowed.
module GitGuard
  # @return [Array<String>] the subcommands that change history, tags or configuration
  MUTATING = %w[commit tag merge rebase push config].freeze

  # @return [String] stands for an argument whose value is not known when the file is read
  OPAQUE = "\0"

  # @return [Regexp] a command word that is git: `git`, `/usr/bin/git`
  GIT_WORD = %r{\A(?:\S*/)?git\z}

  # @return [Regexp] a local variable, method or constant that holds the git executable
  GIT_EXPRESSION = /\A(?:\w+_)?git(?:_(?:bin|binary|path|executable|command|program))?\z/i

  # @return [Regexp] a shell script that runs git as a command
  SHELL_GIT = %r{(?:\A|[;&|(]\s*)(?:\S*/)?git\s}

  # @return [Array<String>] the options that take a value before the subcommand
  VALUED_OPTIONS = %w[-C -c --git-dir --work-tree --namespace].freeze

  # @return [Array<String>] shells that run a script given with `-c`
  SHELLS = %w[sh bash zsh dash].freeze

  # One place that bypasses the helper.
  #
  # @!attribute [r] file
  #   @return [String]
  # @!attribute [r] line
  #   @return [Integer]
  # @!attribute [r] reason
  #   @return [String]
  # @!attribute [r] source
  #   @return [String] the call, as written
  Offence = Data.define(:file, :line, :reason, :source) do
    # @return [String]
    def to_s = "#{file}:#{line}: #{reason}: #{source.lines.first.strip}"
  end

  # A command as a process call spells it: how git is named, and the words
  # that follow.
  #
  # @!attribute [r] kind
  #   @return [Symbol] `:literal` when the call names git, `:expression` when a variable or constant does,
  #     `:shell` when a shell script runs it
  # @!attribute [r] words
  #   @return [Array<String>] the arguments after git, {OPAQUE} where unknown
  Command = Data.define(:kind, :words) do
    # @return [String, nil] the git subcommand, nil when it cannot be read
    def subcommand
      remaining = words.dup
      until remaining.empty?
        word = remaining.shift
        return nil if word.include?(OPAQUE)

        VALUED_OPTIONS.include?(word) ? remaining.shift : (return word unless word.start_with?("-"))
      end
      nil
    end
  end

  # The words of a literal, `OPAQUE` standing for every interpolation.
  module Words
    module_function

    # @param node [Prism::Node]
    # @return [String, nil] the text of a string-like node, nil for anything else
    def text(node)
      case node
      when Prism::StringNode, Prism::XStringNode then node.unescaped
      when Prism::InterpolatedStringNode, Prism::InterpolatedXStringNode
        node.parts.map { it.is_a?(Prism::StringNode) ? it.unescaped : OPAQUE }.join
      end
    end

    # @param node [Prism::Node]
    # @return [Array<String>] the whitespace-separated words, or one {OPAQUE} for an unknown argument
    def of(node) = text(node)&.split || [OPAQUE]

    # @param node [Prism::Node]
    # @return [Boolean] whether the node is a string whose first thing is an interpolated git executable
    def leads_with_git_expression?(node)
      return false unless node.is_a?(Prism::InterpolatedStringNode) || node.is_a?(Prism::InterpolatedXStringNode)

      first = node.parts.first
      first.is_a?(Prism::EmbeddedStatementsNode) && first.statements.slice.match?(GIT_EXPRESSION)
    end

    # @param node [Prism::Node]
    # @return [Boolean] whether the node names the git executable without spelling it
    def git_expression?(node)
      case node
      when Prism::ConstantReadNode, Prism::LocalVariableReadNode, Prism::ConstantPathNode, Prism::CallNode
        node.name.to_s.match?(GIT_EXPRESSION)
      else false
      end
    end
  end

  # Reads the executable and the arguments of one process call.
  class Invocation
    # @param arguments [Array<Prism::Node>] the arguments of the call
    def initialize(arguments)
      @arguments = arguments.grep_v(Prism::KeywordHashNode)
    end

    # @return [Command, nil] nil when the call does not run git
    def command
      index = executable_index
      return nil unless index

      node = arguments[index]
      rest = arguments[(index + 1)..].map { Words.text(it) || OPAQUE }
      from_executable(node, rest)
    end

    private

    # @return [Array<Prism::Node>]
    attr_reader :arguments

    # The first argument is an environment hash, or a variable that holds one,
    # when something that can be a command follows it.
    #
    # @return [Integer, nil]
    def executable_index
      index = arguments.index { !it.is_a?(Prism::HashNode) }
      return nil unless index

      env_like = !literal?(arguments[index]) && !Words.git_expression?(arguments[index])
      env_like && arguments[index + 1] ? index + 1 : index
    end

    # @param node [Prism::Node]
    # @return [Boolean]
    def literal?(node) = !Words.text(node).nil? || node.is_a?(Prism::ArrayNode)

    # @param node [Prism::Node]
    # @param rest [Array<String>]
    # @return [Command, nil]
    def from_executable(node, rest)
      return Command.new(kind: :expression, words: rest) if Words.git_expression?(node)
      return Command.new(kind: :expression, words: Words.of(node).drop(1) + rest) if Words.leads_with_git_expression?(node)
      return from_array(node, rest) if node.is_a?(Prism::ArrayNode)

      words = Words.of(node)
      return Command.new(kind: :literal, words: words.drop(1) + rest) if words.first&.match?(GIT_WORD)

      shell_script(words.first, rest)
    end

    # @param node [Prism::ArrayNode] `%w[git commit]` or `["git", "commit"]`
    # @param rest [Array<String>]
    # @return [Command, nil]
    def from_array(node, rest)
      words = node.elements.map { Words.text(it) || OPAQUE }
      return nil unless words.first&.match?(GIT_WORD)

      Command.new(kind: :literal, words: words.drop(1) + rest)
    end

    # @param shell [String, nil] the command word
    # @param rest [Array<String>] its arguments
    # @return [Command, nil] a command when `shell -c SCRIPT` runs git
    def shell_script(shell, rest)
      return nil unless shell && !shell.include?(OPAQUE) && SHELLS.include?(File.basename(shell))

      script = rest[(rest.index("-c") || return) + 1]
      Command.new(kind: :shell, words: []) if script&.match?(SHELL_GIT)
    end
  end

  # Finds the methods a spec defines that delegate to `HermeticGit`.
  class Delegates < Prism::Visitor
    # @param sources [Hash{String => String}] file name to source
    # @return [Set<Symbol>] the names whose every definition mentions `HermeticGit`
    def self.of(sources)
      collector = new
      sources.each_value { Prism.parse(it).value.accept(collector) }
      collector.hermetic
    end

    # @return [Hash{Symbol => Array<Boolean>}] for each method name, whether each definition delegates
    attr_reader :definitions

    def initialize
      super
      @definitions = Hash.new { |hash, key| hash[key] = [] }
    end

    # @param node [Prism::DefNode]
    # @return [void]
    def visit_def_node(node)
      definitions[node.name] << node.slice.include?("HermeticGit")
      super
    end

    # @return [Set<Symbol>]
    def hermetic = definitions.select { |_, delegating| delegating.all? }.keys.to_set
  end

  # Walks one file.
  class Scanner < Prism::Visitor
    # @return [Array<Symbol>] the Kernel methods that start a process
    KERNEL_SPAWNERS = %i[system spawn exec].freeze

    # @return [Hash{String => Array<Symbol>, nil}] receivers that start a process; nil means any method
    RECEIVERS = {
      "Kernel" => KERNEL_SPAWNERS, "Process" => %i[spawn exec], "IO" => %i[popen], "Open3" => nil, "PTY" => %i[spawn]
    }.freeze

    # @return [Array<Prism::Node>] what was found, in file order
    attr_reader :offences

    # @param file [String]
    # @param source [String]
    # @param delegates [Set<Symbol>] wrapper names known to run git through `HermeticGit`
    def initialize(file:, source:, delegates: Set.new)
      super()
      @file = file
      @delegates = delegates
      @offences = []
      Prism.parse(source).value.accept(self)
    end

    # @param node [Prism::CallNode]
    # @return [void]
    def visit_call_node(node)
      if spawner?(node)
        judge(node, Invocation.new(node.arguments&.arguments || []).command)
      elsif wrapper?(node)
        judge_wrapper(node)
      end
      super
    end

    # @param node [Prism::XStringNode] a backtick or `%x` command
    # @return [void]
    def visit_x_string_node(node) = judge_script(node)

    # @param node [Prism::InterpolatedXStringNode]
    # @return [void]
    def visit_interpolated_x_string_node(node)
      judge_script(node)
      super
    end

    private

    # @return [String]
    attr_reader :file

    # @return [Set<Symbol>]
    attr_reader :delegates

    # @param node [Prism::CallNode]
    # @return [Boolean] whether the call starts a process
    def spawner?(node)
      return KERNEL_SPAWNERS.include?(node.name) if node.receiver.nil?

      methods = RECEIVERS.fetch(node.receiver.slice.delete_prefix("::"), :none)
      methods != :none && (methods.nil? || methods.include?(node.name))
    end

    # @param node [Prism::CallNode]
    # @return [Boolean] whether the call looks like a git wrapper
    def wrapper?(node)
      node.name.to_s.match?(/git/i) && !node.arguments.nil?
    end

    # @param node [Prism::Node] a command in backticks
    # @return [void]
    def judge_script(node)
      words = Words.of(node)
      command =
        if Words.leads_with_git_expression?(node) then Command.new(kind: :expression, words: words.drop(1))
        elsif words.first&.match?(GIT_WORD) then Command.new(kind: :literal, words: words.drop(1))
        end
      judge(node, command)
    end

    # @param node [Prism::Node]
    # @param command [Command, nil]
    # @return [void]
    def judge(node, command)
      return unless command

      case command.kind
      when :literal then flag(node, "runs git directly, not through HermeticGit") unless command.subcommand == "ls-files"
      when :shell then flag(node, "runs git from a shell script, not through HermeticGit")
      when :expression
        flag(node, "runs git #{command.subcommand} without the hermetic environment") if mutating?(command) && !node.slice.include?("ENVIRONMENT")
      end
    end

    # @param node [Prism::CallNode] a call to something named like git, which is no process call
    # @return [void]
    def judge_wrapper(node)
      return if node.receiver&.slice == "HermeticGit" || delegates.include?(node.name)

      subcommand = node.arguments.arguments.filter_map { Words.text(it) }.find { MUTATING.include?(it) }
      flag(node, "runs git #{subcommand} through a wrapper that does not use HermeticGit") if subcommand
    end

    # @param command [Command]
    # @return [Boolean]
    def mutating?(command) = MUTATING.include?(command.subcommand)

    # @param node [Prism::Node]
    # @param reason [String]
    # @return [void]
    def flag(node, reason)
      offences << Offence.new(file:, line: node.location.start_line, reason:, source: node.slice)
    end
  end

  module_function

  # @param sources [Hash{String => String}] file name to source
  # @param exempt [Array<String>] file name suffixes that may run git on their own: the helper itself
  # @return [Array<Offence>] every offence in every source
  def offences(sources, exempt: [])
    checked = sources.reject { |file, _| exempt.any? { file.end_with?(it) } }
    delegates = Delegates.of(checked)
    checked.flat_map { |file, source| Scanner.new(file:, source:, delegates:).offences }
  end
end
