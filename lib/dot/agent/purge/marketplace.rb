# frozen_string_literal: true

require "json"

module Dot
  module Agent
    class Purge
      # The plugins an agent installed itself, listed and removed by the agent's
      # own command line and never by touching its files. Each run is tied to
      # the folder dota looked at, whatever the environment says, so a dota
      # pointed at another home cannot reach the real one.
      #
      # An agent's `--keep-data` is passed where it has one: what a plugin saved
      # is the agent's, and nothing could bring it back.
      class Marketplace
        # One installed plugin.
        #
        # @!attribute [r] id
        #   @return [String] what the agent calls it
        # @!attribute [r] remove
        #   @return [Array<String>] the arguments that remove it
        # @!attribute [r] reinstall
        #   @return [Array<String>] the command that would install it again
        Plugin = Data.define(:id, :remove, :reinstall)

        # What the agent said is installed.
        #
        # @!attribute [r] plugins
        #   @return [Array<Plugin>]
        # @!attribute [r] notes
        #   @return [Array<String>] what is there and stays, or why nothing could be read
        # @!attribute [r] known
        #   @return [Boolean] false when the agent could not be asked
        Answer = Data.define(:plugins, :notes, :known) do
          # @return [Boolean]
          def known? = known
        end
        # @return [Answer] of an agent there is nothing to say about
        Answer::EMPTY = Answer.new(plugins: [], notes: [], known: true)

        # @return [Integer] how long an agent may take to list its plugins; removing one has no limit, since
        #   stopping it half way is worse than waiting
        LIST_SECONDS = 30

        # @return [Array<String>] what the agent writes when it removes a plugin, relative to its folder
        WRITES = [].freeze

        # @param home [AgentHomes::Home]
        # @param paths [Paths]
        # @param runner [Sources::Runner]
        # @return [Marketplace, nil] nil for a folder that is not there, or is no agent's
        def self.for(home, paths:, runner:)
          type = { "claude" => Claude, "codex" => Codex, "grok" => Grok, "pi" => Pi, "amp" => Manual, "opencode" => Manual, "antigravity" => Antigravity }[home.name]
          type.new(home:, user_home: paths.home, runner:) if type && File.directory?(home.root)
        end

        # @param home [AgentHomes::Home]
        # @param user_home [String]
        # @param runner [Sources::Runner]
        def initialize(home:, user_home:, runner:)
          @home = home
          @user_home = user_home
          @runner = runner
        end

        # @return [String] the agent's program
        def program = home.name

        # @return [Answer]
        def list
          return unread("#{program} is not on PATH, so its marketplace plugins were not looked at") unless executable

          read
        rescue JSON::ParserError, KeyError, TypeError, NoMethodError
          unread("its list of plugins could not be understood, so none is touched")
        rescue Errno::ETIMEDOUT
          unread("`#{program}` did not list its plugins within #{LIST_SECONDS} seconds, so none is touched")
        rescue SystemCallError => e
          unread("its plugins could not be listed, so none is touched: #{e.message}")
        end

        # What is behind a link is likely somebody's dotfiles, and the agent
        # would write there.
        #
        # @param record [InstallRecord] whose own links do not count
        # @return [String, nil] a link on the way to anything the agent writes when it removes a plugin
        def link(record)
          [home.root, *self.class::WRITES.map { File.join(home.root, it) }]
            .filter_map { AgentHomes::Way.link(it, root: home.root, home: File.expand_path(user_home)) }.find { !record.own_link?(it) }
        end

        # @param plugin [Plugin]
        # @return [String, nil] what went wrong
        def remove(plugin)
          out, err, status = run(*plugin.remove)
          "`#{[program, *plugin.remove].join(" ")}` failed: #{(err.strip.empty? ? out : err).strip.lines.last.to_s.strip}" unless status.success?
        rescue SystemCallError => e
          e.message
        end

        private

        # @return [AgentHomes::Home]
        attr_reader :home

        # @return [String]
        attr_reader :user_home

        # @return [Sources::Runner]
        attr_reader :runner

        # @return [Hash{String => String, nil}] what ties the program to {#home}
        def environment = {}

        # @param message [String]
        # @return [Answer]
        def unread(message) = Answer.new(plugins: [], notes: [message], known: false)

        # @return [String, nil] looked up on the runner's PATH, so that nothing but what is there can run
        def executable
          runner.path.split(File::PATH_SEPARATOR).map { File.join(it, program) }.find { File.file?(it) && File.executable?(it) }
        end

        # @param arguments [Array<String>]
        # @param seconds [Numeric, nil]
        # @return [Array(String, String, Process::Status)]
        # @raise [SystemCallError]
        def run(*, seconds: nil)
          runner.capture(executable, *, chdir: user_home, env: { "HOME" => user_home, **environment }, seconds:)
        end

        # @overload json(*arguments)
        #   @param arguments [Array<String>] a command that prints JSON
        # @return [Object]
        # @raise [JSON::ParserError] when it failed, or printed something else
        def json(*)
          out, _err, status = run(*, seconds: LIST_SECONDS)
          raise JSON::ParserError, "failed" unless status.success?

          JSON.parse(out)
        end

        # An empty list and an answer of another shape are not the same: the
        # second must not pass for "everything is gone".
        #
        # @param found [Object]
        # @return [Array]
        # @raise [TypeError] when it is anything else
        def list!(found) = found.is_a?(Array) ? found : raise(TypeError, "not a list")

        # @param id [Object]
        # @return [Boolean] whether it can be given to a command as a name, and not be taken for an option
        def safe?(id) = id.is_a?(String) && id.match?(/\A[^-\s\x00-\x1f][^\x00-\x1f]*\z/)
      end
    end
  end
end
