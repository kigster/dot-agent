# frozen_string_literal: true

# What the README promises, read back out of it: the commands in the Usage
# table, every command word in the fenced shell blocks, and the links the
# Instructions table names. The README is the guide for the product, so a spec
# compares these lists with the product instead of trusting two hand-kept
# copies to agree.
module ReadmeGuide
  # @return [String] the README at the repository root
  PATH = File.expand_path("../../README.md", __dir__)

  # @return [Regexp] a Usage table row: its first cell, in backticks
  ROW = /\A\|\s*`dota (?<words>[^`]+)`\s*\|/

  # @return [Regexp] a fenced block of shell
  FENCE = /^```(?:bash|sh|shell)\n(?<body>.*?)^```/m

  # @return [Regexp] the word after `dota` where a command is being run, not mentioned
  INVOCATION = /(?:\A|\s|\$\()dota\s+(?<word>[a-z][a-z-]*)(?:\s+(?<next_word>[a-z][a-z-]*))?/

  # @return [Regexp] a row of the Instructions table: the link, first in backticks
  LINK_ROW = /\A\|\s*`(?<link>[^`]+AGENTS\.md|[^`]+CLAUDE\.md)`/

  module_function

  # @param groups [Array<String>] commands that only hold subcommands, like `config`
  # @return [Array<Array<String>>] the command words of each Usage table row, in order
  def usage_rows(groups:)
    File.readlines(PATH).filter_map { ROW.match(it) }.map { command_words(it[:words], groups:) }
  end

  # @param groups [Array<String>] commands that only hold subcommands
  # @return [Array<Array<String>>] the distinct command words of every `dota` call in a shell block
  def shell_commands(groups:)
    File.read(PATH).scan(FENCE).flatten.flat_map { it.lines.flat_map { |line| invocations(line, groups:) } }.uniq
  end

  # @return [Array<String>] the instruction links of the Instructions table, as written:
  #   `~/AGENTS.md`, `$CODEX_HOME/AGENTS.md` and so on
  def instruction_links
    section = File.read(PATH)[/^### Instructions\n(.*?)(?=^## )/m, 1]
    section.lines.filter_map { LINK_ROW.match(it)&.[](:link) }
  end

  # @param text [String] a table cell such as `generate [OPTIONS]`, `config validate [FILE]`, `completion bash\|zsh`
  # @param groups [Array<String>]
  # @return [Array<String>] the command name, plus its subcommand for a group
  def command_words(text, groups:)
    first, second = text.split
    groups.include?(first) ? [first, second] : [first]
  end

  # @param line [String] one line of a shell block
  # @param groups [Array<String>]
  # @return [Array<Array<String>>] each `dota` call on it, comments ignored
  def invocations(line, groups:)
    line.sub(/\s#\s.*/, "").to_enum(:scan, INVOCATION).map do
      match = Regexp.last_match
      groups.include?(match[:word]) ? [match[:word], match[:next_word]] : [match[:word]]
    end
  end
end
