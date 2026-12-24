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

  # `git add --all`. A filter is a program git runs, and a repository inside
  # this one becomes a link, so both are left to git.
  #
  # @param dir [String] the top of a repository
  # @return [Boolean] whether it is done
  def add?(dir)
    special = Dir.glob("**/{.git,.gitattributes}", File::FNM_DOTMATCH, base: dir) - [".git"]
    return false if special.any? { File.basename(it) == ".git" || File.read(File.join(dir, it)).include?("filter") }

    repository = repository_at(dir) or return false
    repository.index.add_all
    repository.index.update_all
    repository.index.write
    true
  end

  # `git commit`, unless there is nothing to commit, about which git complains.
  #
  # @param dir [String]
  # @param message [String]
  # @return [Boolean] whether it is done
  def commit?(dir, message)
    repository = repository_at(dir) or return false
    tree = repository.index.write_tree(repository)
    parents = repository.head_unborn? ? [] : [repository.head.target]
    return false if message.strip.empty? || File.exist?(File.join(repository.path, "MERGE_HEAD")) ||
                    (parents.any? ? parents.first.tree.oid == tree : repository.index.none?)

    Rugged::Commit.create(repository, tree:, message: "#{message.chomp}\n", update_ref: "HEAD", author:, committer: author, parents:)
    true
  end

  # `git push origin BRANCH`, when that is the branch checked out.
  #
  # @param dir [String]
  # @param branch [String] its name, or `HEAD`
  # @param upstream [Boolean] whether the branch follows it from now on
  # @return [Boolean] whether it is done; not when origin has commits this branch lacks, which git refuses in words of its own
  def push?(dir, branch, upstream:)
    repository = repository_at(dir) or return false
    head = repository.head
    name = head.name.delete_prefix("refs/heads/")
    return false unless [name, "HEAD"].include?(branch)

    repository.remotes["origin"].push(["#{head.name}:#{head.name}"])
    repository.branches[name].upstream = repository.branches["origin/#{name}"] if upstream
    true
  rescue Rugged::Error
    false
  end

  # @param dir [String]
  # @return [Rugged::Repository, nil] nil when it is not the top of a repository with a working tree
  def repository_at(dir)
    Rugged::Repository.new(dir) if File.directory?(File.join(dir, ".git"))
  end

  # @return [Hash]
  def author = { name: "Alan Turing", email: "alan.turing@manchester.edu", time: Time.now }
end
