# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # One handler, with the event and the matcher it is filed under.
      #
      # @!attribute [r] event
      #   @return [String] such as "PreToolUse"
      # @!attribute [r] matcher
      #   @return [String, nil] nil when its group has none
      # @!attribute [r] handler
      #   @return [Hash{String => Object}] the handler as an agent's file holds it
      Entry = Data.define(:event, :matcher, :handler) do
        # @return [Array] what the handler runs, whatever its other settings say
        def runs = handler.values_at("type", "command", "args", "url", "server", "tool", "prompt")

        # @param other [Entry]
        # @return [Boolean] whether other runs the same thing at the same point, with another setting changed
        def variant?(other) = self != other && event == other.event && runs == other.runs

        # What a person recognises it by. A URL is cut before its query, which may hold a token.
        #
        # @return [String] such as `PreToolUse(Bash) guard.sh`
        def label
          what = handler["script"] || handler["command"] || handler["url"]&.sub(/\?.*/m, "?…")&.sub(%r{//[^/@]*@}, "//") ||
                 [handler["server"], handler["tool"]].compact.join("/")
          what = "#{handler["type"]} #{handler["prompt"].to_s[0, 40]}" if what.empty?
          "#{event}#{"(#{matcher})" if matcher} #{what.lines.first.to_s.chomp}"
        end
      end
    end
  end
end
