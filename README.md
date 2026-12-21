# RustyRuby

<img align="right" src="assets/concepts/rustyruby-mascot-v1.png" alt="Rusty spots a ruby worth keeping" width="120">

**Write the Ruby you want to read. Ship a native executable.**

RustyRuby compiles a statically checked [subset of Ruby](docs/differences-from-ruby.md)
to Rust. Keep Ruby’s blocks, collections and expressive DSLs. Get Rust’s
compiler checks, ahead-of-time optimization and access to Rust crates.
The person running your binary doesn’t need Ruby installed.

[Run the script](#get-started) · [See three apps](#one-ruby-rule-three-interfaces) · [Build with an agent](#agent-skills) · [Add a feature](#add-a-ruby-feature-or-gpui-kit-component)

![The Ruby Job — Rusty finds the jewel with three lines of Ruby and has the getaway car waiting](assets/concepts/rustyruby-heist-v3.png)

**Keep the Ruby. Rusty handles the getaway.**

That’s [real code on Rusty’s card](examples/programs/ruby_job.rb). Run it with
CRuby or compile it with `rustyrb`. Either way, the prize is Ruby.

```ruby
gems = ["Ruby", "Diamond"]
prize = gems.find { |gem| gem == "Ruby" }
puts prize
```

## What would you take on the job?

**A tool you can hand to someone.** Take a report your team runs every
Monday. Build it for your users’ platform and give them a single command.
No Ruby version manager, Gemfile or Bundler on their machines.
For a [multi-file example](docs/application-guide.md#write-package-and-test-a-three-class-app),
see how a Ruby class calls a Rust crate through a typed binding. You can even
[test hand-written Rust with Ruby specs](experiments/spec_workflow/README.md#test-hand-written-rust).

**A way into Rust for a Ruby team.** Start with a small piece of code you
already trust. Run the same cases under CRuby and RustyRuby. Keep familiar
idioms like [Data records](docs/getting-started.md#try-a-data-record),
pattern matching, keyword arguments and enumerable pipelines. Open
`rustyrb examples` and move the cursor between Ruby and the generated Rust
to see how a missing value becomes an `Option`.

**Less code for an agent to read and change.** Ask an agent to move the
overtime threshold from 40 hours to 35. In the [Crew Roster](examples/crew_roster/resource.rb),
one calculation feeds the warning, validation and shift report across three
interfaces. You can review the change and test 35 and 36 hours without
reading three implementations. On a metered AI plan, less code in the prompt
and the reply can save time and money. [See what we counted](#counting-tokens).

## One Ruby rule, three interfaces

“Ask before deleting a crew member.” Here’s the line that says it.

```ruby
actions :create, :read, :update, :delete, confirm: [:delete]
```

[StreamWeaver](https://github.com/fkchang/stream_weaver) inspired the idea of
describing a screen in Ruby. The [same roster declaration](examples/crew_roster/README.md)
drives three apps that can share one SQLite database.

| Terminal | Native macOS | Web |
| --- | --- | --- |
| [Ratcn](packages/rustyruby-ratcn/README.md) | [GPUI Kit](packages/rustyruby-gpui/README.md) | [Topcoat](packages/rustyruby-topcoat/README.md) |

<details>
<summary>How much does the application developer write?</summary>

The [Project Manager](examples/project_manager/resource.rb) starter takes 18 nonblank
lines of Ruby, including sample data. CRuby evaluates the declaration.
The generator supplies the platform adapters and storage bindings. Each app
compiles to Rust. Change the declaration and regenerate the views you want.

With [Nobu](docs/nobu.md) installed, run these commands in a fresh directory.

```sh
rustyrb-resource new tasks --example projects
cd tasks
rustyrb-resource generate --ui all
```

Choose `tui`, `desktop` or `web` for a single interface.
[Run the apps against one database](resources/README.md#share-one-database).

</details>

## If the agent writes Rust, what do I want to read?

At [Rails World 2026](https://www.youtube.com/watch?v=vDjW_dRyKXY&t=1804s),
David Heinemeier Hansson described a division of labor he loves. He tells an
agent what he wants, the agent writes Rust, and he never has to look at it.

Here’s the part worth keeping in your hands. Six months from now, someone
asks, “If the driver’s name is blank, do we still have a driver?”

```ruby
driver = crew.dig(:driver, :name)&.strip&.upcase
puts driver || "Unassigned"
```

A missing name prints `Unassigned`. Three spaces produce a blank line.
An empty string is truthy in Ruby. Now you know exactly which decision to
revisit. [Try it and follow the Ruby into Rust](packages/rustyruby-learn/README.md#compare-ruby-with-generated-rust).

<a id="counting-tokens"></a>

<details>
<summary>How many tokens does that save?</summary>

The assignment above takes **17 tokens**. This hand-written Rust equivalent
for the sample names takes **33**, starting with an existing nested map.

```rust
let driver = crew.get("driver")
    .and_then(|person| person.get("name"))
    .map(|name| name.trim().to_uppercase());
```

Both counts use `o200k_base`, including internal whitespace and excluding
the final newline. Ruby’s `strip` and Rust’s `trim` differ on some whitespace.
For `priority >= 0`, both languages take **4 tokens**.

Fewer tokens can lower usage charges and shorten generation time. The gain
depends on what the agent reads, writes and retries. Asking it to read the
entire generated Rust file can erase the saving. Measure a complete change
before projecting the cost of an application.

</details>

<details>
<summary>What if English had a test suite?</summary>

“Overtime requires a department” leaves room for interpretation. Does 40
hours count? What if someone types ` Unassigned `? The [Ruby rule](examples/crew_roster/resource.rb)
makes those choices executable. Run the boundary cases across all three views.

Rust checks types, ownership and borrowing in the generated program.
[Native tests](docs/getting-started.md#test-the-first-idea) check the examples
you specify. [The Ruby Koans](koans/README.md) compare behavior with CRuby.
Neither proves every possible input meets your business requirements.

</details>

<details>
<summary>How much of my existing Ruby can I reuse?</summary>

Start with a self-contained method, script or command-line tool. RustyRuby
supports a growing subset of Ruby with signed 64-bit integers, statically
inferred types and explicit handling of optional values. Dynamic metaprogramming
and arbitrary gems can require a different design or a binding.
[Check the language guide](docs/differences-from-ruby.md) and
[see how the compiler works](docs/compiler-guide.md).

</details>

<!-- Link each published article beside its example. Keep unpublished drafts local. -->

## Get started

Use Ruby 3.4+ on macOS or Linux with a C compiler and linker.
Until the [RubyGems prerelease](docs/getting-started.md#install-the-rubygems-prerelease)
is published, use the checkout or [local preview gems](docs/preview-install.md).

<details>
<summary>Install from RubyGems once the prerelease is available</summary>

```sh
gem install rustyruby --pre
rustyrb setup
rustyrb doctor
```

Choose [Nobu](docs/nobu.md) for the full collection or pick individual tools.

</details>

### Try RustyRuby from GitHub

```sh
git clone https://github.com/fkchang/rustyruby.git
cd rustyruby
bin/rustyrb setup --no-repl
bin/rustyrb build --release examples/programs/ruby_job.rb
./ruby_job
bin/rustyrb university
```

The executable prints `Ruby`. University opens five guided exercises.
The first build can take several minutes.
[Build a binary and run native tests](docs/getting-started.md#start-with-one-file),
[try a Data record](docs/getting-started.md#try-a-data-record) or
[explore Ruby and Rust side by side](docs/getting-started.md#see-the-rust-behind-the-ruby).

## Add a Ruby feature or GPUI Kit component

Start in your app with the installed CLI. In the checkout use `bin/rustyrb`
and add `--local` to the generator commands.

| Generate an editable starter | Try it |
| --- | --- |
| `rustyrb new-ruby-feature integer_abs2` | [Compare the binding with CRuby](docs/extensions.md#teach-the-compiler-a-ruby-method) |
| `rustyrb new-gpui-kit-component priority_picker` | [Demo and test a native control](docs/extensions.md#build-a-desktop-component) |

Run `rustyrb makepr PATH` on a trusted bundle to check it and preview the
files locally. [Contribute the same files upstream](docs/extensions.md#send-the-same-files-upstream).

## Agent skills

`rustyrb skills` lists the bundled guides. Run `rustyrb skills install` in
your app for Codex or `rustyrb skills install --to .claude/skills` for Claude Code.
[See example prompts](docs/extensions.md#agent-skills).
