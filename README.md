# RustyRuby

<img align="right" src="assets/concepts/rustyruby-mascot-v1.png" alt="Rusty spots a ruby worth keeping" width="120">

**An elaborate operation. A very short script.**

RustyRuby compiles a statically checked [subset of Ruby](docs/differences-from-ruby.md)
to Rust. Write the Ruby you want to read. Ship a native executable that
runs without Ruby installed.

[Run the card](#get-started) · [Three apps, one rule](docs/field-guides/one-rule.org) · [Agent skills](#agent-skills) · [Join the crew](#add-a-ruby-feature-or-gpui-kit-component)

Ruby’s blocks and expressive DSLs. Rust’s memory safety and native performance.
Expensive taste. **We know a guy.**

![The Ruby Job — Rusty finds the jewel with three lines of Ruby and has the getaway car waiting](assets/concepts/rustyruby-heist-v3.png)

**Keep the Ruby. Rusty handles the getaway.**

And yes, [the code on Rusty’s card](examples/programs/ruby_job.rb) runs.

```ruby
gems = ["Ruby", "Diamond"]
prize = gems.find { |gem| gem == "Ruby" }
puts prize
```

Run it with CRuby. Compile it with `rustyrb`. Either way, the prize is Ruby.

## Field guides

| Take the job | What you’ll do |
| --- | --- |
| [01 · The Ruby Job](docs/field-guides/the-ruby-job.org) | Compile the card, inspect the Rust and catch a missing driver. |
| [02 · Where did the extra hour come from?](docs/field-guides/one-rule.org) | Keep Grace’s time card at 36 hours. Change one rule and follow it into three apps. |

GitHub renders both Org guides with headings, code, tables and diagrams.
[See what the optional viewer adds](#replay-friday-at-the-vault).

## Eleven people. Three casinos. One vault.

The clever part of *Ocean’s Eleven* is that Danny only has to get into
one vault. Apparently Terry Benedict was a big believer in “Don’t Repeat Yourself.”

Now Danny wants the crew roster on his Mac. Livingston lives in a terminal.
Linus wants a browser. And nobody wants to find out halfway through the job
that somebody accidentally deleted the getaway driver.

```ruby
actions :create, :read, :update, :delete, confirm: [:delete]
```

**Three interfaces. One place to change the rules.** That line comes from the
[real Crew Roster](examples/crew_roster/resource.rb). Its
[StreamWeaver](https://github.com/fkchang/stream_weaver)-inspired Ruby DSL
describes the fields, screens, actions and validation for three apps that
can share one SQLite database.

| Livingston’s terminal | Danny’s Mac | Linus’s browser |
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

## The part where Danny changes the plan

Grace worked 36 hours. Yesterday that meant no overtime. Today it means
one hour of overtime. Her time card hasn’t changed. What did?

[Follow the edit](docs/field-guides/one-rule.org) from `hours - 40` to
`hours - 35`. One calculation feeds the warning, validation and shift report.
That’s less code for an agent to [read and write](#counting-tokens), and one
decision for you to review. You’ll still want to test all three interfaces.

### Replay Friday at the vault

**Want to see the field guides in their full glory?** Try the
[StreamWeaver Doc Viewer for Chrome](https://chromewebstore.google.com/detail/streamweaver-doc-viewer/odjjednfpfiagefgpcfdlelldphmpcgj).
Open [Grace’s shift](docs/field-guides/one-rule.org) on GitHub, click **View rendered**,
then choose **Replay Friday** and press **Play**.

Watch the clock hit 1 pm. Same time card. Two different answers.

[![StreamWeaver Doc Viewer paused after Grace’s 36th hour, with zero overtime hours under the old policy and one under the new policy. Below, a zoomable diagram connects the rule and database to all three apps.](assets/guides/friday-at-the-vault.png)](docs/field-guides/one-rule.org)

## So who’s driving?

At [Rails World 2026](https://www.youtube.com/watch?v=vDjW_dRyKXY&t=1804s),
David Heinemeier Hansson described a division of labor he loves. He tells an
agent what he wants, the agent writes Rust, and he never has to look at it.

Fair enough. But six months from now, I’d still like to read the part
where we decided whether a blank name counts as having a driver.

```ruby
driver = crew.dig(:driver, :name)&.strip&.upcase
puts driver || "Unassigned"
```

A missing name prints `Unassigned`. Three spaces produce a blank line.
An empty string is truthy in Ruby. Now you know exactly which decision to
revisit.

[Fix the driver check](docs/field-guides/the-ruby-job.org), then put the cursor
on the Ruby and see the corresponding Rust in [Examples](packages/rustyruby-learn/README.md#compare-ruby-with-generated-rust).

Of course Rusty’s driving. He arranged the car while Danny was explaining the plan.

<a id="counting-tokens"></a>

<details>
<summary>How many tokens does that save?</summary>

The original `driver = crew.dig(:driver, :name)&.strip&.upcase` assignment takes **17 tokens**. This hand-written Rust equivalent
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

## Pick your next job

- **Ship a tool.** Turn [a report](docs/application-guide.md#write-package-and-test-a-three-class-app) into a native command. Call Rust crates through typed bindings and [test Rust with Ruby specs](experiments/spec_workflow/README.md#test-hand-written-rust).
- **Bring your Ruby.** Try [Data records](docs/getting-started.md#try-a-data-record), pattern matching and collection pipelines. Compare an existing method under both runtimes before porting more.
- **Look up a method.** Run `rustyrb catalog Array` or [inspect a method and its limits](docs/differences-from-ruby.md#look-up-a-method).
- **Automate a repair.** [Preview or apply compiler edits](docs/compiler-guide.md#repair-a-program-before-running-tests) with `rustyrb repair` or [connect an MCP client](docs/compiler-guide.md#connect-a-local-mcp-client).
- **Repair an edit.** [Review compiler suggestions and keep a local session open](docs/compiler-guide.md#review-a-suggested-repair) with `rustyrb serve`.
- **Check an edit.** [Watch Ruby changes and select affected native tests](docs/compiler-guide.md#check-an-edit-before-building) with `rustyrb check` and `rustyrb test --affected`.
- **Recheck a suite.** [Inspect effects and reuse individual test passes](docs/compiler-guide.md#reuse-individual-native-test-passes) with `rustyrb test --cached`.
- **Prepare an agent prompt.** [Use a compact map and task-specific catalog notes](docs/method-map.md#prepare-a-short-agent-prompt) with `rustyrb context`.
- **Find callers.** Use [the method map](docs/method-map.md) to follow a Red Leader search through the compiler in text or JSON.
- **Design a typed helper.** Try [inline RBS and borrowing](docs/tutorials/contracts.md) with an empty array, a missing score and a string lookup.
- **See what got faster.** [Follow the benchmarks and commits](docs/engineering/ruby-to-rust-performance.md) from a 4 KiB string copy to an 8× speedup on Red Leader’s long-field search test.
- **Build with an agent.** Give it the [skills](#agent-skills), ask for a working change and review the behavior in Ruby.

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

After the job, the crew eats at [Nobu](docs/nobu.md). Choose the full
collection at setup or order à la carte.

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
[Build a binary and run native tests](docs/getting-started.md#start-with-one-file) or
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
Use `rustyruby-optimize` to audit an app, benchmark an edit or revisit a
baseline after a compiler change. Try the [Red Leader matcher study](examples/chat_canvas/scale/matcher/README.md).
[See example prompts](docs/extensions.md#agent-skills).
