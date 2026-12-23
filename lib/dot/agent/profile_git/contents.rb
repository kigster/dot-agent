# frozen_string_literal: true

require "stringio"

module Dot
  module Agent
    class ProfileGit
      # Reads many blobs with few git processes, where `git cat-file blob`
      # would need one each. It asks git for the sizes first, then for as many
      # blobs at a time as fit in the limit, so that the profile's whole
      # history is never in memory at once.
      #
      # Git answers with a line `<name> <type> <size>`, after which
      # `--batch` prints that many bytes and a newline, or with a line
      # `<name> missing`. What it prints may hold secrets, so an error names the
      # object and git's reason, and never quotes anything else.
      #
      # @example
      #   Dot::Agent::ProfileGit::Contents.new { |*arguments, stdin:| Open3.capture2("git", *arguments, stdin_data: stdin) }
      #                                   .each(["e69de29bb2d1d6434b8b29ae775ad8c2e48c5391"]) { |name, bytes| }
      class Contents
        # @return [Integer] how many bytes are asked for at a time; one larger blob is asked for by itself
        LIMIT = 16 * 1024 * 1024

        # @param limit [Integer]
        # @yieldparam arguments [Array<String>] of a git command
        # @yieldparam stdin [String] what it reads
        # @yieldreturn [Array(String, String)] its stdout and stderr, once it succeeded
        def initialize(limit: LIMIT, &ask)
          @limit = limit
          @ask = ask
        end

        # @param names [Array<String>] the blobs, as full object names
        # @yieldparam name [String] each once
        # @yieldparam bytes [String] what it holds, as a binary string
        # @return [void]
        # @raise [ConfigError] when git does not have one, or it is no blob
        def each(names, &)
          batches(names.uniq).each { read(it, &) }
        end

        private

        # @return [Integer]
        attr_reader :limit

        # @return [Proc]
        attr_reader :ask

        # @param names [Array<String>]
        # @return [Array<Array<String>>] the same names, in the same order
        def batches(names)
          return [] if names.empty?

          io, said = answers("--batch-check", names)
          total = 0
          names.each_with_object([]) do |name, batches|
            size = size(io, name, said)
            total += size
            next batches.last << name if batches.any? && total <= limit

            batches << [name]
            total = size
          end
        end

        # @param names [Array<String>]
        # @yieldparam name [String]
        # @yieldparam bytes [String]
        # @return [void]
        def read(names)
          io, said = answers("--batch", names)
          names.each { yield it, content(io, it, said) }
        end

        # @param how [String] the option of `git cat-file`
        # @param names [Array<String>]
        # @return [Array(StringIO, String)] git's answers, one after the other, and what it wrote to stderr
        def answers(how, names)
          out, said = ask.call("cat-file", how, "--buffer", stdin: names.map { "#{it}\n" }.join)
          [StringIO.new(out.b), said]
        end

        # @param io [StringIO]
        # @param name [String]
        # @param said [String]
        # @return [Integer]
        # @raise [ConfigError] when git did not answer with a blob of that name
        def size(io, name, said)
          header = io.gets("\n").to_s.chomp
          size = header[/\A#{name} blob (\d+)\z/, 1]
          size ? Integer(size) : failed!(header[/\A#{name} (?:missing|\w+ \d+)\z/] || "no answer for #{name}", said)
        end

        # @param io [StringIO]
        # @param name [String]
        # @param said [String]
        # @return [String]
        # @raise [ConfigError]
        def content(io, name, said)
          size = size(io, name, said)
          bytes = io.read(size).to_s
          failed!("#{name} cut short", said) unless bytes.bytesize == size && io.getc == "\n"
          bytes
        end

        # @param what [String]
        # @param said [String]
        # @return [void]
        # @raise [ConfigError]
        def failed!(what, said)
          raise ConfigError, "git could not read the state of your profile: #{[what, Checkout.redact(said).strip].reject(&:empty?).join(": ")}"
        end
      end
    end
  end
end
