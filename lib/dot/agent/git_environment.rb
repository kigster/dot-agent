# frozen_string_literal: true

module Dot
  module Agent
    # What every program dota starts must not inherit: the variables that tie
    # git to one repository. `GIT_DIR` wins over `git -C DIR`, and git sets it
    # itself for hooks and aliases, so a dota started from one would commit,
    # push or pull another repository than the one it names.
    #
    # `GIT_CONFIG_COUNT` and `GIT_CONFIG_PARAMETERS` stay. git lists them with
    # the others, but they carry settings: the identity to commit as,
    # `safe.directory`, a credential helper. Containers and CI depend on them,
    # and without them a commit would silently be made as somebody else. They
    # cannot move the working tree: git reads `core.worktree` from the
    # repository's own configuration only. They can change a remote, as
    # `~/.gitconfig` can: `remote.origin.pushurl` sends a push elsewhere, so
    # a push says which address it went to.
    module GitEnvironment
      # Every other name `git rev-parse --local-env-vars` prints, in the
      # versions of git still in use; a spec compares the two.
      #
      # @return [Array<String>]
      NAMES = %w[
        GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_CONFIG GIT_OBJECT_DIRECTORY GIT_DIR GIT_WORK_TREE GIT_IMPLICIT_WORK_TREE GIT_GRAFT_FILE GIT_INDEX_FILE GIT_NO_REPLACE_OBJECTS
        GIT_REPLACE_REF_BASE GIT_PREFIX GIT_INTERNAL_SUPER_PREFIX GIT_SHALLOW_FILE GIT_COMMON_DIR
      ].freeze

      # @return [Hash{String => nil}] the environment argument of `spawn` that removes them
      UNSET = NAMES.to_h { [it, nil] }.freeze
    end
  end
end
