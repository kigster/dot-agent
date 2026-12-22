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

        # A password with a `/` or a space in it. git reads it as the port: what
        # follows the host's `:` is no port number, and an `@` comes later.
        #
        # @return [Regexp]
        SPLIT_USERINFO = %r{://[^/\[:]*:(?!\d*(?:/|\z))[^@]*@}

        # A URL with its `://` mistyped or left out: `https:/user:pw@host`,
        # `https//token@host`, `user:pw@host/path`.
        #
        # @return [Regexp]
        MISTYPED_USERINFO = %r{\A(?:(?:https?|ftps?)(?::/*|//)[^/@]*|(?:(?:git|ssh|git\+ssh|ssh\+git)(?::/*|//))?[^/@]*:[^/@]+)@}i

        # @return [Regexp] a path on this machine, or git's `ext::` command: neither carries userinfo
        #   of its own, and both may hold spaces
        NOT_AN_ADDRESS = %r{\A(?:/|\.\.?/|~[^/:@]*(?:/|\z)|ext::)}

        module_function

        # @param text [String] an address as the user typed it
        # @return [Boolean] whether it carries something that may be a secret: any userinfo
        #   on a URL other than an SSH one, or a userinfo with a `:` in it on any address
        def present?(text)
          match = URL_USERINFO.match(text) or return scp_secret?(text) || mistyped?(text)
          return true unless ssh?(match[:scheme])

          secret?(match[:userinfo])
        end

        # @param address [String] one whole address
        # @return [String] address, with everything before its last `@` masked as `***` when it
        #   carries what may be a secret; the scheme stays
        def mask(address)
          return address unless present?(address)

          "#{address[%r{\A[a-z][a-z0-9+.-]*://}i]}***@#{address.rpartition("@").last}"
        end

        # @param text [String] anything dota is about to print
        # @param address [String, nil] an address text may quote, masked as a whole: a mistyped
        #   one cannot be told from the words around it
        # @return [String] text with the whole userinfo of every URL masked as `***`,
        #   except a plain user name in an SSH URL; a byte that is not valid UTF-8 becomes `?`
        def redact(text, address: nil)
          text = text.to_s.scrub("?")
          text = text.gsub(address) { mask(address) } unless address.to_s.empty?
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

        # @param text [String]
        # @return [Boolean] whether text is a URL typed wrong, with userinfo git would not see as such
        def mistyped?(text)
          !NOT_AN_ADDRESS.match?(text) && (SPLIT_USERINFO.match?(text) || MISTYPED_USERINFO.match?(text))
        end

        # @param text [String]
        # @return [Boolean] whether text has whitespace no address holds: only a path on this
        #   machine, or an `ext::` command, may
        def stray_whitespace?(text) = text.match?(/\s/) && !NOT_AN_ADDRESS.match?(text)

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
