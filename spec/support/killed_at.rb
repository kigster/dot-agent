# frozen_string_literal: true

require "fileutils"

# Prepended in the forked child only: the process kills itself at one step.
module KilledAt
  # @param step [Symbol]
  # @param folder [String] the plugins/ it is replacing one in
  # @return [void]
  def self.arm(step, folder)
    die = -> { Process.kill("KILL", Process.pid) && sleep }
    File.singleton_class.prepend(Module.new do
      define_method(:rename) do |from, to|
        super(from, to).tap do
          die.call if step == :set_aside && to.start_with?("#{folder}/") && to.end_with?("-replaced")
          die.call if step == :swapped && to == "#{folder}/one"
          die.call if step == :refetch_set_aside && to.include?("/.sources/") && to.end_with?("-replaced")
        end
      end
    end)
    FileUtils.singleton_class.prepend(Module.new do
      define_method(:cp) { |*args, **options| super(*args, **options).tap { die.call if step == :copying && args.last.start_with?("#{folder}/") } }
      define_method(:rm_rf) do |list, **options|
        doomed = Array(list).find { it.start_with?("#{folder}/.one.") && File.directory?(it) }
        next super(list, **options) unless step == :deleting && doomed

        File.delete(File.join(doomed, "plugin.json"))
        die.call
      end
    end)
  end
end
