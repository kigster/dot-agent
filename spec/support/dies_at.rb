# frozen_string_literal: true

require "open3"

# Prepended in a forked child only: the process kills itself before the nth
# program it starts or file it renames into place.
module DiesAt
  # @param step [Integer] counted from 1
  # @return [void]
  def self.arm(step)
    left = step
    die = -> { (left -= 1).zero? && Process.kill("KILL", Process.pid) && sleep }
    { Open3 => :capture3, File => :rename, FileUtils => :rm_f }.each do |target, name|
      target.singleton_class.prepend(Module.new { define_method(name) { |*args, **options, &block| die.call; super(*args, **options, &block) } })
    end
  end
end
