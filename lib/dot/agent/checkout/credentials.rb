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

        # @return [Array<String>] schemes where a user name alone is not a secret; for codecommit it is an AWS profile
        USER_NAME_SCHEMES = %w[ssh git+ssh ssh+git codecommit].freeze

        # A password with a `/` or a space in it. git reads it as the port: what
        # follows the host's `:` is no port number, and an `@` comes later.
        #
        # @return [Regexp]
        SPLIT_USERINFO = %r{://[^/\[:]*:(?!\d*(?:/|\z))[^@]*@}

        # The start of a URL whose scheme or `://` is mistyped: `https:/`,
        # `https//`, `https;//`, `htps:/`; for the web's own schemes, `https:` too.
        #
        # @return [Regexp]
        MISTYPED_START = %r{(?<scheme>[a-z][a-z0-9+-]*)(?:[:;.,'"]+/+|//+)|(?<scheme>https?|ftps?)[:;.,]+}i

        # A whole address that is a mistyped URL with userinfo, or
        # `user:pw@host/path` with no scheme at all.
        #
        # @return [Regexp]
        MISTYPED_USERINFO = %r{\A(?:(?!(?:git\+)?ssh\b|ssh\+git\b)(?:#{MISTYPED_START})[^/@]*|(?:#{MISTYPED_START})?[^/@]*:[^/@]+)@}i

        # The same two mistakes inside running text, where whitespace ends an address.
        #
        # @return [Array<Regexp>]
        IN_TEXT = [
          %r{(?<![\w./~-])(?<start>#{MISTYPED_START})(?<userinfo>[^/\s@]*(?:@[^/\s@]*)*)@}i,
          %r{(?<start>(?<scheme>[a-z][a-z0-9+.-]*)://)(?<userinfo>[^/\s\[:]*:(?!\d*(?:[/\s'"]|\z))[^\s@]*)@}i
        ].freeze

        # @return [Regexp] a path on this machine, also as `file://` or with a Windows drive, or
        #   git's `ext::` command: none carries userinfo of its own, and all may hold spaces
        NOT_AN_ADDRESS = %r{\A(?:/|\.\.?/|~[^/:@]*(?:/|\z)|file://|[a-z]:[\\/]|ext::)}i

        module_function

        # @param text [String] an address as the user typed it
        # @return [Boolean] whether it carries something that may be a secret: any userinfo
        #   on a URL other than an SSH one, or a userinfo with a `:` in it on any address
        def present?(text)
          match = URL_USERINFO.match(text) or return scp_secret?(text) || mistyped?(text)
          return true unless user_name_only?(match[:scheme])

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
        # @param address [String, Array<String>, nil] addresses text may quote, masked as a whole: a
        #   mistyped one cannot always be told from the words around it
        # @return [String] text with the whole userinfo of every URL masked as `***`, mistyped ones
        #   included, except a plain user name in an SSH URL; a byte that is not valid UTF-8 becomes `?`
        def redact(text, address: nil)
          text = text.to_s.scrub("?")
          Array(address).reject(&:empty?).sort_by { -it.length }.each { |quoted| text = text.gsub(quoted) { mask(quoted) } }
          text = text.gsub(URL_USERINFO) { hide(Regexp.last_match, "#{Regexp.last_match[:scheme]}://") }
          IN_TEXT.reduce(text) { |masked, pattern| masked.gsub(pattern) { hide(Regexp.last_match, Regexp.last_match[:start]) } }
        end

        # dry-cli quotes the whole command line in its own errors, so what the
        # user typed has to be known before anything is printed.
        #
        # @param argv [Array<String>] the command line
        # @return [Array<String>] the arguments, and values of `--option=value`, that carry what may be a secret
        def in_arguments(argv)
          argv.map { it.start_with?("--") ? it.split("=", 2).last : it }
              .reject { it.match?(/\s/) && !it.include?("/") }.select { present?(it) }
        end

        # @param match [MatchData] with a scheme and a userinfo
        # @param start [String] what to keep in front of the userinfo
        # @return [String] the match with its userinfo masked, unless that is only a user name
        def hide(match, start)
          user_name_only?(match[:scheme]) && !secret?(match[:userinfo]) ? match[0] : "#{start}***@"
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
        def user_name_only?(scheme) = USER_NAME_SCHEMES.include?(scheme.downcase)

        # @param userinfo [String]
        # @return [Boolean] whether it holds more than a user name
        def secret?(userinfo) = userinfo.include?(":")
      end
    end
  end
end
