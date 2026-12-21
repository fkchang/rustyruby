# RustyRuby

<img align="right" src="assets/concepts/rustyruby-mascot-v1.png" alt="Rusty spots a ruby worth keeping" width="136">

**What if English had a test suite?**

“Ask before deleting a crew member.” Here’s the line a Ruby team can review,
whether a teammate or an agent wrote it.

```ruby
actions :create, :read, :update, :delete, confirm: [:delete]
```

In Ruby, the words your team uses to describe a rule can be the code that
enforces it. Cancel the deletion, reload, and check that the record is still there.

**RustyRuby compiles a statically checked [subset of Ruby](docs/differences-from-ruby.md)
to Rust.** Ship a native executable that runs without Ruby, use Rust crates
through typed bindings and inspect the Rust behind each Ruby statement.

[Try it](#get-started) · [Build an app](docs/application-guide.md) · [Extend Ruby](#add-a-ruby-feature-or-gpui-kit-component) · [Agent skills](#agent-skills)

## One Ruby rule, three interfaces

The line above comes from the [Crew Roster](examples/crew_roster/resource.rb).
Its terminal, Mac and web apps share the same declaration and can use the same
SQLite database. Change the rule in one file, regenerate the apps and test all three.

| Terminal | Native macOS | Web |
| --- | --- | --- |
| [Ratcn](packages/rustyruby-ratcn/README.md) | [GPUI Kit](packages/rustyruby-gpui/README.md) | [Topcoat](packages/rustyruby-topcoat/README.md) |

<details>
<summary>How much does the application developer write?</summary>

Generate [Project Manager](examples/project_manager/resource.rb) and the Ruby file you
maintain is 18 nonblank lines, including sample data. CRuby evaluates the declaration.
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
bin/rustyrb run examples/programs/scores.rb -- 72 91 85
bin/rustyrb university
```

The program prints `91`, the first score of at least 80. University opens five
guided exercises. The first build can take several minutes.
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

## Why Ruby?

<details>
<summary>If the agent writes the Rust, what do I review?</summary>

Try [Look up the crew](packages/rustyruby-learn/examples/crew_directory.rb).
What happens when the driver’s name is three spaces? Ruby’s `&.` handles a
missing name, but the blank one survives as an empty string. The reviewer
still has to decide who counts as assigned. [Follow that line into Rust](packages/rustyruby-learn/README.md#compare-ruby-with-generated-rust).

</details>

<details>
<summary>What does a smaller change save?</summary>

Move the overtime threshold from 40 hours to 35 in the
[roster declaration](examples/crew_roster/resource.rb). One calculation feeds
the report, warning and validation. Now check 35 and 36 in every interface.
An agent can make the edit without reading three UI implementations.
If it reads all the generated Rust, the token savings can disappear.

</details>

<details>
<summary>What can we check about the result?</summary>

Rust checks the generated program. Your tests check the behavior you meant.
For Ruby compatibility, run the same cases under CRuby and the native compiler.
[Try the Ruby Koans](koans/README.md) or [test a hand-written Rust crate](experiments/spec_workflow/README.md#test-hand-written-rust).

</details>

<details>
<summary>How does the compiler work?</summary>

[Follow Ruby into Rust](docs/compiler-guide.md), [explore the examples](examples/README.md)
or [debug at Ruby source lines](docs/installed-workflow.md).
For more on the DSL approach, see [StreamWeaver](https://github.com/fkchang/stream_weaver).

</details>

<!-- Add each published article beside its example above. Keep unpublished drafts local. -->

<details>
<summary>Keep the Ruby. Rusty handles the getaway.</summary>

![The Ruby Job](assets/concepts/rustyruby-heist-v3.png)

</details>
