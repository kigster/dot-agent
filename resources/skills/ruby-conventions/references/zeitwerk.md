# Zeitwerk

[Zeitwerk](https://github.com/fxn/zeitwerk) loads a constant from the file whose path matches its name, the first time the constant is used. A path that does not match its constant raises `Zeitwerk::NameError`, but only when something loads it, which is why every project eager-loads in a spec.

## Loaders

A gem uses `Zeitwerk::Loader.for_gem` in its main file. A gem whose name has a dash (`acme-tool`, module `Acme::Tool`) uses `Zeitwerk::Loader.for_gem_extension(Acme)`, which needs `Acme` already defined as a module (or required) before the call. If this gem owns `Acme`, write `module Acme; end` first.

A project that is not a gem pushes its root directory:

```ruby
require "zeitwerk"

loader = Zeitwerk::Loader.new
loader.push_dir("lib")
loader.inflector.inflect("api" => "API", "html" => "HTML", "uuid" => "UUID")
loader.setup
```

The inflection key is the file basename (`"oauth_client"`), the value the constant (`"OAuthClient"`). Keep the loader in a constant (`MyGem::LOADER = loader`) so specs and rake tasks can reach it.

## Rails

Declare abbreviations once, in `config/initializers/inflections.rb`. ActiveSupport derives compound names from them (`OAuth` covers `OAuthClient`):

```ruby
ActiveSupport::Inflector.inflections(:en) do |inflect|
  inflect.acronym "API"
  inflect.acronym "HTML"
  inflect.acronym "UUID"
  inflect.acronym "OAuth"
end
```

To change only the autoloaders and leave `String#camelize` alone, use `config/initializers/zeitwerk.rb` instead:

```ruby
Rails.autoloaders.each do |autoloader|
  autoloader.inflector.inflect("api" => "API", "html" => "HTML", "uuid" => "UUID")
end
```

Rails eager-loads in production, and in test when `config.eager_load` is on (`ENV["CI"].present?` in a generated app). It ships `bin/rails zeitwerk:check`.

## The compliance check

A gem or plain project, in `spec/zeitwerk_spec.rb`. `force: true` also loads the directories excluded with `do_not_eager_load`, so the check covers them too:

```ruby
RSpec.describe "Zeitwerk compliance" do
  it { expect { MyGem::LOADER.eager_load(force: true) }.not_to raise_error }
end
```

Rails, in the same file:

```ruby
require "rails_helper"

RSpec.describe "Zeitwerk compliance" do
  it { expect { Zeitwerk::Loader.eager_load_all }.not_to raise_error }
end
```

A CI step that skips the test framework, as `bundle exec rake zeitwerk:check`:

```ruby
namespace :zeitwerk do
  desc "Verify every file matches its constant"
  task :check do
    require_relative "lib/my_gem"
    MyGem::LOADER.eager_load(force: true)
    puts "Zeitwerk check passed"
  end
end
```
