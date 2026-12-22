# frozen_string_literal: true

require "socket"

# Answers every request on this machine as RubyGems might, and keeps what was asked.
class FakeRubyGems
  # @param answer [String] such as "404 Not Found"
  def initialize(answer)
    @server = TCPServer.new("127.0.0.1", 0)
    @url = "http://127.0.0.1:#{@server.addr[1]}"
    @asked = []
    Thread.new { loop { reply(@server.accept, answer) } }.report_on_exception = false
  end

  # @return [String]
  attr_reader :url

  # @return [Array<String>] the first line of each request
  attr_reader :asked

  # @return [void]
  def close = @server.closed? || @server.close

  private

  # @param client [TCPSocket]
  # @param answer [String]
  # @return [void]
  def reply(client, answer)
    asked << client.gets
    client.write("HTTP/1.1 #{answer}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
    client.close
  end
end
