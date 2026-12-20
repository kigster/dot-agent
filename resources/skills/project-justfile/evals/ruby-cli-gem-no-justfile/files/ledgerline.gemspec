# frozen_string_literal: true

require_relative "lib/ledgerline/version"

Gem::Specification.new do |spec|
  spec.name = "ledgerline"
  spec.version = Ledgerline::VERSION
  spec.authors = ["Alan Turing"]
  spec.email = ["alan.turing@manchester.edu"]

  spec.summary = "Totals the amounts in a plain-text ledger, one account per line."
  spec.description = "ledgerline reads a plain-text ledger where each line holds an account name and an " \
                     "amount, and prints the balance of every account. It needs no database and no " \
                     "configuration, and it reads from a file or from standard input."
  spec.homepage = "https://github.com/alan-turing/ledgerline"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3"

  spec.files = Dir["lib/**/*.rb", "exe/*", "README.md", "LICENSE.txt"]
  spec.bindir = "exe"
  spec.executables = ["ledgerline"]
  spec.require_paths = ["lib"]
  spec.metadata["rubygems_mfa_required"] = "true"
end
