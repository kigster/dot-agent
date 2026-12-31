# frozen_string_literal: true

module Dot
  module Agent
    # Every directory dot-agent reads from or writes to, resolved once and
    # passed down, so nothing below the CLI reads ENV or Dir.home itself.
    #
    # @example
    #   paths = Dot::Agent::Paths.default
    #   paths.skills_source #=> ".../gems/dot-agent-1.0.0/resources/skills"
    #   paths.work          #=> "/home/alan/.local/share/dot-agent"
    #
    # @!attribute [r] codex
    #   @return [String] Codex's home, $CODEX_HOME or ~/.codex
    # @!attribute [r] config_home
    #   @return [String] $XDG_CONFIG_HOME or ~/.config, where opencode and
    #     the agents.md proposal look for a global AGENTS.md
    # @!attribute [r] grok
    #   @return [String] Grok's home, $GROK_HOME or ~/.grok
    # @!attribute [r] pi_agent
    #   @return [String] Pi's agent directory, $PI_CODING_AGENT_DIR or ~/.pi/agent
    # @!attribute [r] profile
    #   @return [String] the personal profile, a private git repository whose
    #     configuration decides everything installed
    Paths = Data.define(:resources, :work, :agents, :claude, :home, :codex, :config_home, :grok, :pi_agent, :profile) do
      # @param env [Hash{String => String}] usually ENV
      # @param home [String] the user's home directory
      # @return [Paths] the defaults, each overridable through env
      # @raise [UsageError] when one of dota's own variables holds a relative path
      def self.default(env: ENV, home: Dir.home)
        new(
          resources: override(env, "DOT_AGENT_RESOURCES") { File.expand_path("../../../resources", __dir__) },
          work: override(env, "DOT_AGENT_ROOT") { File.join(home, ".local", "share", "dot-agent") },
          agents: override(env, "AGENTS_DIR") { File.join(home, ".agents") },
          claude: override(env, "CLAUDE_DIR") { File.join(home, ".claude") },
          home:,
          codex: absolute(env["CODEX_HOME"]) || File.join(home, ".codex"),
          config_home: absolute(env["XDG_CONFIG_HOME"]) || File.join(home, ".config"),
          grok: absolute(env["GROK_HOME"]) || File.join(home, ".grok"),
          pi_agent: absolute(env["PI_CODING_AGENT_DIR"]) || File.join(home, ".pi", "agent")
        )
      end

      # The rule for dota's own variables: an empty value counts as unset, and a
      # relative one is refused, since it would move with the working directory.
      #
      # @param env [Hash{String => String}]
      # @param name [String] the variable
      # @yieldreturn [String] the default
      # @return [String] an absolute path
      # @raise [UsageError] naming the variable
      def self.override(env, name)
        value = env[name].to_s
        return yield if value.empty?
        raise UsageError, "$#{name} is #{value.inspect}; give it an absolute path, or unset it" unless File.absolute_path?(value)

        value
      end

      # The XDG rule, applied to every agent's own variable as well: an empty
      # or relative value counts as unset.
      #
      # @param value [String, nil]
      # @return [String, nil] value when it is an absolute path
      def self.absolute(value) = (value if value && File.absolute_path?(value))

      # @param resources [String]
      # @param work [String]
      # @param agents [String]
      # @param claude [String]
      # @param home [String]
      # @param codex [String] defaults to ~/.codex
      # @param config_home [String] defaults to ~/.config
      # @param grok [String] defaults to ~/.grok
      # @param pi_agent [String] defaults to ~/.pi/agent
      # @param profile [String] defaults to <config_home>/dot-agent/profile
      def initialize(resources:, work:, agents:, claude:, home:,
                     codex: File.join(home, ".codex"), config_home: File.join(home, ".config"),
                     grok: File.join(home, ".grok"), pi_agent: File.join(home, ".pi", "agent"),
                     profile: File.join(config_home, "dot-agent", "profile"))
        super
      end

      # @return [String] the instructions every agent reads, as installed
      def agents_md = File.join(agents, "AGENTS.md")

      # @return [String] the instructions as the gem ships them
      def agents_md_source = File.join(resources, "config", "AGENTS.md")

      # @return [String] the configuration that decides what is installed
      def config_file = File.join(profile, "config", "configuration.yml")

      # @return [Boolean] whether the profile is the one every command finds without --profile
      def default_profile? = profile == File.join(config_home, "dot-agent", "profile")

      # @return [String] the file that says a directory is a profile, and which format it is in
      def marker = File.join(profile, ".dot-agent.yml")

      # @return [String] the profile's own instructions, added to the generic ones
      def additions = File.join(profile, "config", "AGENTS.md")

      # @return [String] the profile's context, copied to ~/.agents/context
      def context = File.join(profile, "context")

      # @return [String] the neutral skeleton `generate` copies into a new profile
      def profile_template = File.join(resources, "profile")

      # @return [String] the template every configuration starts from
      def example_config = File.join(resources, "configuration.example.yml")

      # @return [String] the small configurations `configure` offers beside it
      def starting_configurations = File.join(resources, "configurations")

      # @return [String] what `configure` says about each block of the example, and each agent it knows
      def topics = File.join(resources, "configuration.topics.yml")

      # @return [String] the answers the last `configure` was given, the defaults of the next
      def customizations = File.join(profile, ".dota.customizations.yml")

      # @return [String] the JSON schema `config validate` checks against
      def config_schema = File.join(resources, "configuration.schema.json")

      # @return [String] skills authored in this gem
      def skills_source = File.join(resources, "skills")

      # @return [String] the document `concept explain` prints, the only copy of it
      def explanation = File.join(gem_root, "docs", "dota-explanation.adoc")

      # @return [String] the flowcharts `concept show` and `concept mermaid` draw
      def concept_diagrams = File.join(resources, "concept")

      # @return [String] the flowcharts of the review cycle
      def sdlc_diagrams = File.join(concept_diagrams, "sdlc")

      # @return [String] the template of the page `concept mermaid` puts them in
      def concept_page = File.join(concept_diagrams, "mermaid.html.erb")

      # @return [String] the vendored library that draws them
      def merbmaid = File.join(gem_root, "vendor", "merbmaid", "lib", "merbmaid.rb")

      # @return [String] the TypeScript a generated plugin is assembled from
      def hooks_source = File.join(resources, "hooks")

      # @return [String] the record of every hook `dota hooks` added, and to which file
      def hooks_record = File.join(work, "hooks.json")

      # @return [String] remembers that the rugged gem could not be installed here
      def rugged_memo = File.join(work, "rugged-not-installed")

      # @return [String] the vendored rules that tell a secret
      def secret_rules = File.join(gem_root, "vendor", "gitleaks", "rules.json")

      # @return [String] where sources are cloned or run
      def staging = File.join(work, ".sources")

      # @return [String] the assembled skills, before the copy into ~/.agents
      def skills = File.join(work, "skills")

      # @return [String] the assembled plugin bundles
      def plugins = File.join(work, "plugins")

      private

      # What ships beside lib/ and is not installed anywhere, so no variable moves it.
      #
      # @return [String] the directory of the gem, or of its checkout
      def gem_root = File.expand_path("../../..", __dir__)
    end
  end
end
