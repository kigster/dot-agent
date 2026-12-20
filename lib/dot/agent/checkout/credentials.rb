# frozen_string_literal: true

module Dot
  module Agent
    module Checkout
      # What a repository address may say about who is asking. A password or
      # token in a URL is copied by git into `.git/config` and offered to the
      # credential helper, which may store it, so checkout refuses one before
      # git starts. A plain user name in an SSH address (`git@github.com:...`)
      # is not a secret.
      module Credentials
        # @return [Regexp] a URL and everything between its `://` and the last `@` before the first `/`
        URL_USERINFO = %r{(?<scheme>[a-z][a-z0-9+.-]*)://(?<userinfo>[^/\s]*)@}i

        # @return [Regexp] an scp-like address, `user@host:path`, with whatever precedes its `@`
        SCP_USERINFO = %r{\A(?<userinfo>[^/@]*)@[^/]*:}

        # @return [Array<String>] schemes where a user name alone is not a secret
        SSH_SCHEMES = %w[ssh git+ssh ssh+git].freeze

        module_function

        # @param text [String] an address as the user typed it
        # @return [Boolean] whether it carries something that may be a secret: any userinfo
        #   on a URL other than an SSH one, or a userinfo with a `:` in it on any address
        def present?(text)
          match = URL_USERINFO.match(text) or return scp_secret?(text)
          return true unless ssh?(match[:scheme])

          secret?(match[:userinfo])
        end

        # @param text [String] anything dota is about to print
        # @return [String] text with the whole userinfo of every URL masked as `***`,
        #   except a plain user name in an SSH URL
        def redact(text)
          text.gsub(URL_USERINFO) do
            match = Regexp.last_match
            ssh?(match[:scheme]) && !secret?(match[:userinfo]) ? match[0] : "#{match[:scheme]}://***@"
          end
        end

        # @param text [String]
        # @return [Boolean] whether an scp-like address has a userinfo with a secret in it
        def scp_secret?(text)
          match = SCP_USERINFO.match(text)
          !match.nil? && secret?(match[:userinfo])
        end

        # @param scheme [String]
        # @return [Boolean]
        def ssh?(scheme) = SSH_SCHEMES.include?(scheme.downcase)

        # @param userinfo [String]
        # @return [Boolean] whether it holds more than a user name
        def secret?(userinfo) = userinfo.include?(":")
      end
    end
  end
end
