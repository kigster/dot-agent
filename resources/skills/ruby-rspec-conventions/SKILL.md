---
name: ruby-rspec-conventions
description: "RSpec conventions for rspec, testing and any automated test or Ruby test in a spec file: subject first, lazy let instead of local or instance variables, nested describe blocks that each override one let, one-line it { is_expected } and rspec-its its(:attr), described_class, matchers, mocking with verified doubles, and FactoryBot build over create. Use whenever writing, reviewing or fixing RSpec specs, describe do blocks or *_spec.rb files in any Ruby project."
license: MIT
metadata:
  version: "2.0"
---

# RSpec

A spec is a tree of scenarios. The outer block builds the subject from `let`s; each nested block changes one `let` and states what is now true, one line per fact.

## Rules

1. `subject` comes first in its block, followed by a blank line, then the `let`s.
1. State lives in `let` (lazy) or `let!` (built even when unreferenced). No local variables, instance variables or constants inside a spec.
1. A scenario is a nested `describe 'when ...'` (or `context`) that overrides one `let`, the one it is about, and inherits the rest.
1. One fact per example, one line each: `it { is_expected.to ... }`. Properties go through [rspec-its](https://github.com/rspec/rspec-its): `its(:gears) { is_expected.to eq(5) }`.
1. Dots in `its` are poor taste: one is tolerated (`its(:"tires.thickness")`), more is not. Prefer a nested `describe` with a new `subject`.
1. Never use `should` or `should_not`. Write `it { is_expected.to ... }`.
1. `expect { }` is for raises and changes only: `it { expect { divide }.to raise_error(ZeroDivisionError) }`, `expect { user.activate }.to change(user, :active)`.
1. Refer to the class under test as `described_class`, never by name.
1. Doubles are verified: `instance_double(UserRepository)`, not `double`. Stub with `allow(...).to receive`, then assert with `have_received`.
1. `before` only stubs or performs a side effect. Setup that builds data is a `let`.
1. Use `shared_examples` when two subjects share a contract.
1. Build test data with [FactoryBot](https://github.com/thoughtbot/factory_bot) factories in `spec/factories`, using `build` or `build_stubbed`. `create` only in the few specs that test persistence.
1. `spec_helper.rb` requires `rspec/its`. The project depends on the `rspec` meta-gem, not `rspec-core` alone.

## The shape

```ruby
RSpec.describe Bicycle do
  subject(:bike) { described_class.new(tires:, gears:, material:) }

  let(:material) { :carbon_fiber }
  let(:gears) { 5 }
  let(:tires) { :mountain }

  describe 'when a carbon fiber bike has mountain tires' do
    its(:weight_kg) { is_expected.to eq(12) }
    its(:gears) { is_expected.to eq(5) }

    describe 'its wheels' do
      subject { bike.wheels }

      its(:thickness) { is_expected.to be > 0.012 }
    end
  end

  describe 'when the bike is aluminum' do
    let(:material) { :aluminum }

    its(:weight_kg) { is_expected.to eq(15) }
  end

  describe 'when the bike has street tires' do
    let(:tires) { :street }

    it { is_expected.to be_street_legal }
  end

  describe 'when the bike has six gears' do
    let(:gears) { 6 }

    its(:gears) { is_expected.to eq(6) }
  end

  describe '#ride' do
    subject(:ride) { bike.ride(distance_km) }

    let(:distance_km) { 10 }

    it { is_expected.to be_a(Ride) }

    describe 'when the distance is negative' do
      let(:distance_km) { -1 }

      it { expect { ride }.to raise_error(ArgumentError) }
    end
  end
end
```

## Collaborators

```ruby
RSpec.describe UserService do
  subject(:service) { described_class.new(repo:) }

  let(:repo) { instance_double(UserRepository, save: true) }

  describe 'when creating a user' do
    before { service.create(name: 'Alan Turing') }

    it { expect(repo).to have_received(:save).once }
  end
end
```

## Setup

`bundle add rspec rspec-its --group test`, `bundle exec rspec --init`, and `--format progress --color` in `.rspec`. Run one file with `bundle exec rspec spec/models/user_spec.rb`, one example with `:<line>`.
