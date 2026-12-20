# frozen_string_literal: true

require "fileutils"
require "shellwords"

# Real executable scripts standing in for editors. Each records its arguments,
# one per line, and may replace the file it was given, so a spec asserts the
# exact argument vector and what an edit leaves behind.
#
# Include it in a group that defines `scripts_dir`, a directory for the
# scripts and their records.
module EditorScripts
  # @param name [String] the program name
  # @param replacement [String, nil] what the script writes into the file it is given
  # @param status [Integer] the exit status
  # @param signal [String, nil] a signal the script sends itself, instead of exiting, as a killed editor does
  # @return [String] the script's path
  def install_editor(name, replacement: nil, status: 0, signal: nil)
    FileUtils.mkdir_p(scripts_dir)
    path = File.join(scripts_dir, name)
    File.write(path, script_body(name, replacement, status, signal))
    FileUtils.chmod(0o755, path)
    path
  end

  # @param name [String] a program installed with install_editor
  # @return [Array<String>, nil] its arguments, or nil when it never ran
  def arguments_of(name)
    record = File.join(scripts_dir, "#{name}.argv")
    File.read(record).lines(chomp: true) if File.exist?(record)
  end

  private

  # @return [String]
  def script_body(name, replacement, status, signal)
    lines = ["#!/bin/sh", "printf '%s\\n' \"$@\" > #{Shellwords.escape(File.join(scripts_dir, "#{name}.argv"))}"]
    lines += ["for file; do :; done", "printf '%s' #{Shellwords.escape(replacement)} > \"$file\""] if replacement
    lines << (signal ? "kill -#{signal} $$" : "exit #{status}")
    "#{lines.join("\n")}\n"
  end
end
