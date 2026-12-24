# frozen_string_literal: true

require "rugged"

# Commits and pushes without starting git, through libgit2: about 5 ms each,
# where a process takes 30 for `add` and `commit` and 65 for `push`.
#
# Only for seeding. What `dota` does is tested with the git it really uses.
module GitInProcess
  # No configuration of the machine reaches a spec ({HermeticGit}).
  %i[system global xdg].each { Rugged::Settings["search_path_#{it}"] = "/nonexistent" }

  module_function

  # Stages everything and commits it, even when nothing changed.
  #
  # @param dir [String]
  # @param message [String]
  # @return [void]
  def commit_all(dir, message)
    repository = Rugged::Repository.new(dir)
    index = repository.index
    index.add_all
    index.update_all
    index.write
    Rugged::Commit.create(repository, tree: index.write_tree(repository), message: "#{message.chomp}\n", update_ref: "HEAD",
                                      author:, committer: author, parents: repository.head_unborn? ? [] : [repository.head.target_id])
  end

  # Pushes the branch that is checked out to `origin`.
  #
  # @param dir [String]
  # @param upstream [Boolean] whether the branch follows it from now on
  # @return [void]
  def push(dir, upstream:)
    repository = Rugged::Repository.new(dir)
    head = repository.head
    repository.remotes["origin"].push(["#{head.name}:#{head.name}"])
    name = head.name.delete_prefix("refs/heads/")
    repository.branches[name].upstream = repository.branches["origin/#{name}"] if upstream
  end

  # @return [Hash]
  def author = { name: "Alan Turing", email: "alan.turing@manchester.edu", time: Time.now }
end
