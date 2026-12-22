# frozen_string_literal: true

module Dot
  module Agent
    class Purge
      # What would be removed for one agent, and what is left and why. Worked
      # out once, when it is made: what is shown is what is confirmed.
      class Plan
        # @param home [AgentHomes::Home]
        # @param homes [AgentHomes]
        # @param record [InstallRecord]
        # @param marketplace [Marketplace, nil]
        def initialize(home:, homes:, record:, marketplace:)
          @home = home
          @homes = homes
          @record = record
          @marketplace = marketplace
          @left = {}
          @unread = home.places.flat_map(&:unreadable).uniq
          unread.each { left[it] = "it cannot be read, so nobody knows what is in it" }
          @entries = home.places.flat_map { entries_in(it) }
          home.places.each { |place| place.strays.reject { record.wrote?(it) }.each { left[it] = "not a skill or plugin dota recognises" } }
          @answer = marketplace ? answer_of(marketplace) : Marketplace::Answer::EMPTY
        end

        # @return [AgentHomes::Home]
        attr_reader :home

        # @return [Marketplace, nil]
        attr_reader :marketplace

        # @return [Array<Entry>] files, folders and links to remove
        attr_reader :entries

        # @return [Hash{String => String}] path => why it is left
        attr_reader :left

        # @return [Array<String>] the paths that could not be looked at
        attr_reader :unread

        # @return [Array<Marketplace::Plugin>] what the agent's own command line is to remove
        def plugins = answer.plugins

        # @return [Array<String>] what to know about the agent's own installer
        def notes = answer.notes

        # @return [Integer]
        def size = entries.size + plugins.size

        # @return [Boolean]
        def empty? = size.zero?

        # @return [String] the agent, for a person
        def name = shared? ? "~/.agents" : home.name

        # @return [String] the same, with what somebody should know before they say yes
        def title = shared? ? "~/.agents, which all agents share" : name

        private

        # @return [AgentHomes]
        attr_reader :homes

        # @return [InstallRecord]
        attr_reader :record

        # @return [Marketplace::Answer]
        attr_reader :answer

        # @return [Boolean]
        def shared? = home.name == "shared"

        # @param marketplace [Marketplace]
        # @return [Marketplace::Answer] with the plugins as notes when removing them would write behind a link
        def answer_of(marketplace)
          answer = marketplace.list
          link = marketplace.link(record) if answer.plugins.any?
          return answer unless link

          answer.with(plugins: [], notes: answer.notes + answer.plugins.map { "#{it.id} stays: removing it would write through the link #{link}, which purge does not follow" })
        end

        # @param place [AgentHomes::Place]
        # @return [Array<Entry>]
        def entries_in(place)
          items = place.items.reject { record.wrote?(it.path) }
          if items.any? && (link = place.link_on_the_way)
            left[place.directory] = "reached through the link #{link}, which purge does not follow" unless link == place.directory && record.own_link?(link)
            return []
          end

          items.select { deletable?(it) }.filter_map { entry(it) }
        end

        # @param item [AgentHomes::Item]
        # @return [Entry, nil] nil when it holds something that cannot be read: it could neither be backed up nor compared
        def entry(item)
          Entry.new(item:, fingerprint: SafePath.fingerprint(item.path))
        rescue SystemCallError => e
          unread << item.path
          left[item.path] = "it cannot be read: #{Sources::Labels.printable(e.message)}"
          nil
        end

        # @param item [AgentHomes::Item]
        # @return [Boolean]
        def deletable?(item)
          return true if item.link?

          real = File.realpath(item.path)
          left[item.path] = "an agent keeps it for itself" if homes.agents_own?(real)
          left[item.path] = "your home, an agent's folder or dota's own is in it" if homes.holds_a_home?(real)
          !left.key?(item.path)
        end
      end
    end
  end
end
