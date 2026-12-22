# frozen_string_literal: true

require "json"

module Dot
  module Agent
    class Secrets
      # The rules, the specific ones first, so a line is named after the most
      # specific thing that is wrong with it.
      class Rules
        # What gitleaks does not report: it wants a value to look random, which
        # passwords do not, and knows no password in an address.
        #
        # @return [Array<Hash{String => Object}>] in the format of the vendored file
        OWN = [
          { "id" => "url-password", "description" => "a password in an address", "keywords" => ["://"],
            "regex" => %q{[a-zA-Z][a-zA-Z0-9+.-]*://[^\s/:@'"<>]*:([^\s/@'"$<>{}]{3,})@} },
          { "id" => "bearer-token", "description" => "a bearer token", "keywords" => ["bearer"], "entropy" => 3.0,
            "regex" => '(?i)\bbearer[ \t]+((?=[a-z._~+/-]*\d)[\w.~+/-]{16,}=*)' },
          { "id" => "sk-key", "description" => "an API key", "keywords" => ["sk-"], "entropy" => 2.5, "regex" => '\bsk-(?:or-v1-)?([0-9a-f]{32,})\b' },
          { "id" => "named-secret", "description" => "a password or token", "keywords" => %w[passw passphrase secret token key credential],
            "regex" => "(?i)(?:passw(?:or)?d|passphrase|secret|token|api[_.-]?key|access[_.-]?key|private[_.-]?key|credential)[\\w-]{0,8}[\"'`]?" \
                       "[ \\t]*(?:=>|:=|=|:)[ \\t]*[\"'`]?((?=[^\\s\"'`]*\\d)(?=[^\\s\"'`]*[a-z])[^\\s\"'`$<>(){}\\[\\],;]{8,})(?=[\"'`\\s,;]|\\z)" },
          { "id" => "quoted-password", "description" => "a password", "keywords" => %w[passw passphrase],
            "regex" => "(?i)(?:passw(?:or)?d|passphrase)[\\w-]{0,8}[\"'`]?[ \\t]*(?:=>|:=|=|:)[ \\t]*[\"'`]([^\\s\"'`$<>(){}]{8,})[\"'`]" }
        ].freeze

        # @return [String] the rule that reports anything that looks random, which lock files are full of
        GENERIC = "generic-api-key"

        # @param file [String] vendor/gitleaks/rules.json
        # @return [Rules]
        def self.load(file)
          data = JSON.parse(File.read(file, encoding: Encoding::UTF_8))
          generic, specific = data["rules"].partition { it["id"] == GENERIC }
          new(specific + OWN + generic, data["allowlist"])
        end

        # @param rules [Array<Hash>]
        # @param allowlist [Hash] what is no secret under any rule
        def initialize(rules, allowlist)
          shared = Allowlist.new(allowlist.except("paths"))
          @rules = rules.map { Rule.new(it, shared:) }
          @noisy = allowlist["paths"].map { Rule.expression(it) }
        end

        # @param text [String] binary
        # @param file [String] its path
        # @return [Array<Array(Integer, String)>] the byte each match starts at, and what it looks like
        # @raise [Regexp::TimeoutError]
        def matches(text, file)
          lower = text.downcase(:ascii)
          skipped = noisy.any? { it.match?(file) } ? GENERIC : nil
          rules.reject { it.id == skipped }.select { it.applies?(lower, file) }.flat_map { |rule| rule.matches(text).map { [it, rule.what] } }
        end

        private

        # @return [Array<Rule>]
        attr_reader :rules

        # @return [Array<Regexp>] paths of images, lock files and the like
        attr_reader :noisy
      end
    end
  end
end
