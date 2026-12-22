# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Hooks
      # A file hooks go into. {SettingsFile} shares one with other programs;
      # {PluginFile} owns a whole one. Both plan a {Change} and write nothing
      # until it is carried out, and both say what is still dota's: `installed`,
      # and `edited` for what is not any more.
      class Destination
        # @param path [String]
        # @param claim [Claim] what the record says dota added there
        # @param home [String]
        # @return [Destination] the kind the claim is about
        def self.for(path, claim, home:) = (claim.plugin? ? PluginFile : SettingsFile).new(path:, agent: claim.agent, claim:, home:)

        # @param path [String]
        # @param agent [String]
        # @param claim [Claim, nil]
        # @param home [String]
        def initialize(path:, agent:, claim:, home:)
          @path = path
          @agent = agent
          @claim = claim
          @home = home
        end

        private

        # @return [String]
        attr_reader :path

        # @return [String]
        attr_reader :agent

        # @return [Claim, nil]
        attr_reader :claim

        # @return [String]
        attr_reader :home

        # @return [String] the path, `~/…` when under $HOME
        def label = Sources::Labels.new(work: path, home:).tilde(path)

        # @return [String, nil] what the file holds; nil when there is none
        # @raise [ConfigError] when it is a link, or not a file
        def content
          SafePath.reject_link!(path)
          return File.read(path, encoding: Encoding::UTF_8) if File.file?(path)

          raise ConfigError, "#{label} is not a file" if File.exist?(path)
        end

        # The file is read again right before it is replaced, since an agent may
        # have written it after the plan was made.
        #
        # @param expected [String, nil] what the plan was made from
        # @return [void]
        # @raise [Error] when something else is there now
        def unchanged!(expected)
          raise Error, "#{label} changed while dota was working, so it was left alone; run the command again" unless content == expected
        end
      end
    end
  end
end
