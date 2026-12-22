# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Local
        # Copies the skills and plugins somebody had before dota into the
        # private profile, and has the configuration install them.
        class Gather < Command
          desc "Copy the skills and plugins you had before dota into your profile, so `dota install` installs them everywhere"

          option :except, type: :array, default: [], desc: "Leave out what is in these directories: DIR,DIR"
          option :skills, type: :array, desc: "Take only the skills of these names, and no plugins: NAME,NAME"
          option :dry_run, type: :boolean, default: false, aliases: ["-n"], desc: "Say what would be copied; ask nothing, change nothing"

          example ["", "--dry-run", "--except ~/.codex/skills,~/.grok", "--skills pdf,tidy"]

          # @param except [Array<String>]
          # @param skills [Array<String>, nil]
          # @param profile [String, nil] a profile other than the default
          # @param dry_run [Boolean]
          # @return [void]
          def call(except: [], skills: nil, profile: nil, dry_run: false, **)
            Dot::Agent::Gather.new(paths: paths(profile:), reporter:, prompt:).call(except:, skills:, dry_run:)
          end
        end
      end
    end
  end
end
