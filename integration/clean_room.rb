# frozen_string_literal: true

require "digest"
require "fileutils"
require "open3"
require "pty"
require "rbconfig"
require "rubygems/package"
require "timeout"
require "tmpdir"

# What tests the gem as installed, never this checkout. Standard library only:
# it runs beside the gem, not on it.
module Integration
  # A scratch directory with the built gem installed in it, and a clean
  # environment to run commands in: no Bundler, no inherited variables, no path
  # in the real home. `bin/smoke-gem` and `bin/integration-test` both work in one.
  #
  # The real gem directories are read, for the dependencies, and never written.
  class CleanRoom
    # A step that did not do what it had to.
    class Failure < StandardError; end

    # @return [String] the checkout the gem is built from
    ROOT = File.expand_path("..", __dir__)

    # @return [Hash{String => String}] the git identity everything is committed with; a scratch
    #   HOME has no git configuration, and dota never lets git guess one
    IDENTITY = {
      "GIT_AUTHOR_NAME" => "Alan Turing", "GIT_AUTHOR_EMAIL" => "alan.turing@manchester.edu",
      "GIT_COMMITTER_NAME" => "Alan Turing", "GIT_COMMITTER_EMAIL" => "alan.turing@manchester.edu",
      "GIT_CONFIG_NOSYSTEM" => "1", "GIT_TERMINAL_PROMPT" => "0"
    }.freeze

    # @return [String] Ruby that prints the version and the directory of the dot-agent RubyGems
    #   activates, the one the `dota` binstub would load
    ACTIVATED = 'spec = Gem::Specification.find_by_name("dot-agent"); print spec.version, "\t", spec.gem_dir'

    # @return [Array<String>] the executables the gem ships
    COMMANDS = %w[dota pr-review-labels].freeze

    # Runs a whole test: opens a room, hands it over, removes everything, and
    # exits 1 when a step failed.
    #
    # @param name [String] what the test is called in its last line
    # @param gem_file [String, nil] a built gem to test; nil builds one
    # @yieldparam room [CleanRoom]
    # @return [void]
    def self.open(name, gem_file: nil)
      # One stream for the transcript and the closing line, in the order they happen.
      $stdout.sync = true
      Dir.mktmpdir("dot-agent-#{name}") do |scratch|
        # The real path: macOS keeps temporary directories behind a link.
        yield new(scratch: File.realpath(scratch), gem_file:)
      rescue Failure => e
        warn("\n#{name}: FAILED: #{e.message}")
        exit 1
      end
      warn("#{name}: scratch directory removed")
    end

    # @return [IO] where the transcript goes
    attr_reader :out

    # @return [String, nil] the gem under test; nil until {#install_gem} has built one
    attr_reader :artifact

    # @param scratch [String] a directory this run may fill and remove
    # @param gem_file [String, nil] a built gem to test; nil builds one
    # @param out [IO] where the transcript goes
    # @param gem_path [Array<String>] the real gem directories, read for the dependencies
    def initialize(scratch:, gem_file: nil, out: $stdout, gem_path: Gem.path)
      @scratch = scratch
      @artifact = gem_file && File.expand_path(gem_file)
      @out = out
      @gem_path = gem_path
      FileUtils.mkdir_p(%w[gems home tmp].map { path(it) })
    end

    # Builds the gem unless it was given one, installs it, and proves it is the
    # one `dota` loads.
    #
    # @return [void]
    # @raise [Failure] when any of that fails
    def install_gem
      obtain
      fingerprint("tested")
      out.puts("\n# install it into a scratch GEM_HOME")
      # The usual umask, so that the folders RubyGems makes say something about the gem and not about this shell.
      umask = File.umask(0o022)
      begin
        run(RbConfig.ruby, File.join(ruby_bindir, "gem"), "install", "--local", "--no-document", artifact)
      ensure
        File.umask(umask)
      end
      check_activation
      check_commands
    end

    # @param label [String]
    # @return [void]
    # @raise [Failure] when the gem changed since it was first read
    def fingerprint(label)
      digest = Digest::SHA256.file(artifact).hexdigest
      @digest ||= digest
      out.puts("  sha256 #{digest}  (#{label})")
      raise Failure, "the gem changed while it was tested" unless digest == @digest
    end

    # @return [String] the version of the gem under test
    def version = @version ||= Gem::Package.new(artifact).spec.version.to_s

    # @return [String] the gem directory of the installed dot-agent
    def installed = File.join(path("gems"), "gems", "dot-agent-#{version}")

    # @param name [String]
    # @return [String] a path inside the scratch directory
    def path(name) = File.join(scratch, name)

    # The environment a command runs in, and nothing else.
    #
    # @param overrides [Hash{String => String}]
    # @return [Hash{String => String}]
    def environment(overrides = {})
      real_gems = gem_path.reject { it.start_with?(scratch) }
      {
        "PATH" => search_path.join(File::PATH_SEPARATOR),
        "HOME" => path("home"), "TMPDIR" => path("tmp"),
        "GEM_HOME" => path("gems"), "GEM_PATH" => [path("gems"), *real_gems].join(File::PATH_SEPARATOR),
        "LANG" => "en_US.UTF-8", "NO_COLOR" => "1", "TERM" => "dumb", **IDENTITY, **overrides
      }
    end

    # Runs one command in the clean environment, with nobody at a terminal, and
    # prints it with its output.
    #
    # @param words [Array<String>] the command
    # @param env [Hash{String => String}] overrides of {#environment}
    # @param chdir [String]
    # @param status [Integer] the exit status it must have; one other than 0 counts as a check
    # @param show [Integer, nil] how many lines of output to print, all when nil
    # @return [String] the whole output, both streams
    # @raise [Failure] on any other exit status
    def run(*words, env: {}, chdir: scratch, status: 0, show: nil)
      out.puts("\n$ #{shorten(words.join(" "))}")
      output, exited = Open3.capture2e(environment(env), *words, unsetenv_others: true, chdir:)
      print_output(output, exited.exitstatus == status ? show : nil)
      out.puts("  #{exited.exitstatus == status ? "ok" : "FAILED"}  #{shorten(words.join(" "))} exits #{status}") unless status.zero?
      return output if exited.exitstatus == status

      raise Failure, "#{shorten(words.first(3).join(" "))} exited #{exited.exitstatus || "on signal #{exited.termsig}"}, not #{status}"
    end

    # Puts a program in front of every other on PATH, so that no real one of
    # that name can be reached.
    #
    # @param name [String]
    # @param body [String] shell
    # @return [void]
    def script(name, body)
      FileUtils.mkdir_p(path("stubs"))
      File.write(path("stubs/#{name}"), "#!/bin/sh\n#{body}\n", perm: 0o755)
    end

    # Runs one command at a terminal and answers its questions, each once it is
    # on the screen.
    #
    # @param words [Array<String>] the command
    # @param answers [Array<Array(String, String)>] what to wait for, and the keys to press then
    # @param env [Hash{String => String}] overrides of {#environment}
    # @param chdir [String]
    # @param within [Numeric] seconds each question, and the end, may take
    # @return [String] what was on the screen
    # @raise [Failure] when a question does not come, or it does not exit 0
    def converse(*words, answers:, env: {}, chdir: scratch, within: 60)
      out.puts("\n$ #{shorten(words.join(" "))}  (at a terminal)")
      screen = +""
      PTY.spawn(environment(env), *words, unsetenv_others: true, chdir:) do |output, keyboard, pid|
        answers.each do |question, keys|
          read_until(output, screen, question, within)
          keyboard.write(keys)
        end
        read_until(output, screen, nil, within)
        exited = Process.wait2(pid).last
        print_output(screen.delete("\r"), nil)
        raise Failure, "#{shorten(words.first(3).join(" "))} exited #{exited.exitstatus.inspect} at a terminal, not 0" unless exited.success?
      end
      screen
    end

    # @param description [String] the same in every run, so that a check can be named
    # @param condition [Boolean]
    # @param because [String, nil] what is wrong, when the condition is false
    # @return [void]
    # @raise [Failure] when the condition is false
    # @raise [ArgumentError] when given a block: `expect "x", list.all? do ... end` hands the
    #   block to this method, and `all?` without one is nearly always true
    def expect(description, condition, because: nil)
      raise ArgumentError, "expect #{description.inspect} takes no block; put its arguments in parentheses" if block_given?

      out.puts("  #{condition ? "ok" : "FAILED"}  #{description}")
      raise Failure, [description, because].compact.join(": ") unless condition
    end

    private

    # @return [String]
    attr_reader :scratch

    # @return [Array<String>]
    attr_reader :gem_path

    # @return [String] where the real Ruby lives, for `ruby` and `gem`
    def ruby_bindir = RbConfig::CONFIG["bindir"]

    # @return [Array<String>] where the clean environment looks for commands, in order
    def search_path = [path("stubs"), path("gems/bin"), ruby_bindir, File.dirname(which("git")), "/usr/bin", "/bin"].uniq

    # Looks only at what comes after the last answer.
    #
    # @param output [IO] the terminal
    # @param screen [String] everything read so far; added to
    # @param text [String, nil] nil reads to the end
    # @param within [Numeric] seconds
    # @return [void]
    # @raise [Failure] when the text does not come
    def read_until(output, screen, text, within)
      seen = +""
      Timeout.timeout(within) do
        until text && seen.include?(text)
          chunk = output.readpartial(4096).force_encoding(Encoding::UTF_8)
          seen << chunk
          screen << chunk
        end
      end
    rescue EOFError, Errno::EIO # Linux says EIO when the program has closed its terminal
      raise Failure, "it ended without asking #{text.inspect}: #{shorten(screen)}" if text
    rescue Timeout::Error
      raise Failure, "still waiting for #{text ? text.inspect : "its end"} after #{within} seconds: #{shorten(screen)}"
    end

    # @param text [String]
    # @return [String] the text without the scratch directory's long name
    def shorten(text) = text.gsub(scratch, "$SCRATCH")

    # @param output [String]
    # @param show [Integer, nil] how many lines, all when nil
    # @return [void]
    def print_output(output, show)
      lines = output.lines
      shown = show ? lines.first(show) : lines
      shown.each { out.puts("  #{shorten(it.chomp)}") }
      out.puts("  ... #{lines.size - shown.size} more lines") if shown.size < lines.size
    end

    # @param program [String]
    # @return [String] the first executable of that name on the PATH this script was started with
    # @raise [Failure] when there is none
    def which(program)
      find(program, ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)) || raise(Failure, "#{program} is not on PATH")
    end

    # @param program [String]
    # @param directories [Array<String>]
    # @return [String, nil] the first executable file of that name in them
    def find(program, directories) = directories.map { File.join(it, program) }.find { File.file?(it) && File.executable?(it) }

    # Takes the gem it was given, or builds one.
    #
    # @return [void]
    # @raise [Failure] when there is no such file or the build fails
    def obtain
      if artifact
        raise Failure, "#{artifact} does not exist; build it first with bin/build-gem" unless File.file?(artifact)

        return out.puts("# the gem under test: #{shorten(artifact)}")
      end

      out.puts("# build the gem")
      built, err, status = Open3.capture3(RbConfig.ruby, File.join(ROOT, "bin", "build-gem"), path("pkg"))
      out.puts(err.lines.map { "  #{it}" }.join)
      raise Failure, "bin/build-gem failed" unless status.success?

      @artifact = built.strip
    end

    # The real gem directories stay on GEM_PATH for the dependencies, so a higher
    # dot-agent installed there would be the one `dota` loads, and every check
    # would test it instead. Asked in the clean environment the commands run in:
    # under `bundle exec` this process sees only the bundle.
    #
    # @return [void]
    # @raise [Failure] naming the version that shadows the scratch install, and where it is
    def check_activation
      found, status = Open3.capture2e(environment, RbConfig.ruby, "-e", ACTIVATED, unsetenv_others: true, chdir: scratch)
      raise Failure, "cannot tell which dot-agent dota loads: #{found.strip}" unless status.success?

      loaded, directory = found.split("\t", 2)
      # Compared as real paths: a temporary directory may sit behind a link (/var is /private/var on macOS).
      if File.realpath(directory) == File.realpath(installed)
        return out.puts("  ok  dota loads dot-agent #{version} from the scratch install")
      end

      raise Failure, "dot-agent #{loaded} in #{File.dirname(directory, 2)} shadows the scratch install of #{version}: dota would load it instead. " \
                     "Uninstall it (gem uninstall dot-agent -v #{loaded}) and run again"
    end

    # {#check_activation} asks about the library. The commands are looked up on
    # PATH, where the real Ruby's directory comes after the scratch one: without
    # this, a gem that lost an executable would be tested through the `dota` of
    # another dot-agent on the machine.
    #
    # @return [void]
    # @raise [Failure] naming the command that is missing or another's
    def check_commands
      COMMANDS.each do |command|
        found = find(command, search_path)
        expect("#{command} is the one this gem installed", found == path("gems/bin/#{command}"), because: "PATH finds #{found || "none"}")
      end
    end
  end
end
