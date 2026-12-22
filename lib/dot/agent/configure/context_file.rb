# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    module Configure
      # One context template and the file of that name in the profile's
      # `context/`. It knows what was there before the editor opened, so it
      # can tell the person's text from the template's.
      class ContextFile
        # @param template [String] the gem's template
        # @param profile [String] the profile
        def initialize(template:, profile:)
          @template = template
          @profile = profile
          @path = SafePath.relative!(File.join("context", File.basename(template)))
          @copied = false
        end

        # @return [String] where it is, relative to the profile
        attr_reader :path

        # @return [String] where it is
        def file = File.join(profile, path)

        # @return [String, nil] why it must not be opened: a link would lead the editor, and so the
        #   text, somewhere the profile does not hold; nil when it may be
        def obstacle
          SafePath.child!(profile, path)
          "#{path} is not a file" if File.exist?(file) && !File.file?(file)
        rescue ConfigError => e
          e.message
        end

        # Copies the template when there is no such file, and remembers what
        # the editor is about to open. A file already there is never written.
        #
        # @return [void]
        def prepare
          unless File.exist?(file)
            FileUtils.mkdir_p(File.dirname(file))
            FileUtils.cp(template, file)
            @copied = true
          end
          @before = text
        end

        # @return [Boolean] whether nobody has written it yet: it is missing, empty, or the template
        def unwritten? = text.strip.empty? || text.strip == File.binread(template).strip

        # @return [Symbol] what the editor left: :gone, when there is no such file any more; :unchanged; :blank, when it was emptied or
        #   holds the template alone; :written, when it holds text the person saved
        def outcome
          return :gone unless File.exist?(file)
          return :unchanged if text == before

          unwritten? ? :blank : :written
        end

        # Takes back a template {#prepare} copied that nobody wrote in, so it
        # is not left for a later commit to take as the person's text.
        #
        # @return [void]
        def tidy
          FileUtils.rm_f(file) if copied && unwritten?
        end

        private

        # @return [String]
        attr_reader :template

        # @return [String]
        attr_reader :profile

        # @return [Boolean] whether {#prepare} made the file
        attr_reader :copied

        # @return [String] what {#prepare} left for the editor
        attr_reader :before

        # @return [String] what the file holds; empty when it is not there
        def text = File.file?(file) ? File.binread(file) : ""
      end
    end
  end
end
