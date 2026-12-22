# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # What a run will do to one file, worked out before anything is written.
      #
      # @!attribute [r] path
      #   @return [String]
      # @!attribute [r] lines
      #   @return [Array<Array(Symbol, String)>] a {Reporter} method and its message, in order
      # @!attribute [r] during
      #   @return [Claim, nil] recorded before the write, so an interrupted run never leaves a hook without an owner
      # @!attribute [r] after
      #   @return [Claim, nil] recorded once the write is done
      # @!attribute [r] write
      #   @return [Proc, nil] nil when the file stays as it is
      Change = Data.define(:path, :lines, :during, :after, :write)
    end
  end
end
