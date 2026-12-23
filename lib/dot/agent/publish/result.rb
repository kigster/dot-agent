# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # What a finished command left behind.
      #
      # @!attribute [r] status
      #   @return [Process::Status]
      # @!attribute [r] out
      #   @return [String] STDOUT
      # @!attribute [r] err
      #   @return [String] STDERR
      Result = Data.define(:status, :out, :err) do
        # @return [Boolean]
        def success? = status.success?

        # @return [String] what the command said, credentials masked: STDERR, else STDOUT
        def detail
          said = Checkout.redact(err).strip
          said.empty? ? Checkout.redact(out).strip : said
        end
      end
    end
  end
end
