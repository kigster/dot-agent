# frozen_string_literal: true

require "forwardable"
require_relative "clock"
require_relative "home"
require_relative "upstream"

module Integration
  # What a step works with: two machines of one person, the bare repository
  # their profile is pushed to, and a repository of skills somebody else keeps.
  # The body of every step runs as a method of this object.
  class World
    extend Forwardable

    # @return [CleanRoom]
    attr_reader :room

    # @return [Home] the machine the profile is made on
    attr_reader :desk

    # @return [Home] the second machine, which clones it
    attr_reader :laptop

    # @return [Upstream]
    attr_reader :upstream

    # @!method expect(description, condition)
    #   @see CleanRoom#expect
    def_delegators :room, :expect

    # @param room [CleanRoom]
    def initialize(room:)
      @room = room
      clock = Clock.new
      @desk = Home.new(room:, name: "desk", clock:)
      @laptop = Home.new(room:, name: "laptop", clock:)
      @upstream = Upstream.new(room:)
    end

    # @return [String] the bare repository the profile is published to
    def remote = room.path("profile.git")

    # @return [String] the commit it holds
    def remote_head = room.run("git", "-C", remote, "rev-parse", "HEAD").chomp

    # @param name [String]
    # @param text [String] its instructions
    # @return [String] a SKILL.md
    def skill(name, text) = "---\nname: #{name}\ndescription: Use when testing dota.\n---\n\n#{text}\n"

    # @return [Array<String>] every file of the user's, on either machine, that is not as they left it
    def lost = [desk, laptop].flat_map { |home| home.lost.map { "#{home.name}: #{it}" } }
  end
end
