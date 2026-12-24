# Extend RustyRuby from your app

[← RustyRuby](../README.md)

## A missing method or control?

| I want to… | Start in the app | Check the result |
| --- | --- | --- |
| [Add a Ruby method](#teach-the-compiler-a-ruby-method) | `rustyrb new-ruby-feature integer_abs2` | `rustyrb feature check rustyrb_features/integer_abs2` |
| [Build a GPUI Kit control](#build-a-desktop-component) | `rustyrb new-gpui-kit-component priority_picker` | `rustyrb component check components/priority_picker` |
| [Contribute either](#send-the-same-files-upstream) | `rustyrb makepr PATH` | Review the local preview before using `--publish` |

These commands generate editable starters. Their names choose the destination.
You supply the behavior. Inside the compiler checkout add `--local` to the
generator commands to use the app paths above.

## Agent skills

The core gem includes the same guides we use in this repository.
Run `rustyrb skills` to list the files. To copy them into an app, choose
the directory your agent reads. Existing edits are preserved.

```sh
rustyrb skills install                       # .agents/skills
rustyrb skills install --to .claude/skills   # Claude Code
```

| Skill | A request to try |
| --- | --- |
| [rustyruby](../.agents/skills/rustyruby/SKILL.md) | “Port this script to RustyRuby. Compare its behavior with CRuby on empty and missing input.” |
| [rustyruby-feature](../.agents/skills/rustyruby-feature/SKILL.md) | “Add Integer#abs2 to my app. Test its supported range and preview the contribution.” |
| [rustyruby-gpui-component](../.agents/skills/rustyruby-gpui-component/SKILL.md) | “Generate a priority picker, test disabled and reset states, and wire it into my desktop editor.” |
| [rustyruby-optimize](../.agents/skills/rustyruby-optimize/SKILL.md) | “Revisit the saved release benchmark after this compiler update. Separate compiler gains from Ruby changes.” |

Use audit mode for findings, optimize mode for measured edits, and revisit
mode to compare against an earlier run. The [Red Leader case study](../examples/chat_canvas/scale/matcher/README.md)
includes a runnable example and raw samples in the source checkout.

A compiler check, a CRuby comparison and a UI test answer different questions.
Ask the agent to show which cases it checked. Example comparisons cover the
inputs exercised. They do not prove equivalence for all Ruby programs.

## Add a Ruby feature or GPUI Kit component

If your app needs a missing Ruby method, you can implement it locally and
contribute the same files. Start in your app with an installed `rustyrb`.
From the RustyRuby checkout, use `bin/rustyrb` and add `--local` to the
generator commands to get the paths shown here.

### Teach the compiler a Ruby method

```sh
rustyrb new-ruby-feature integer_abs2
```

The generator gives you a working `Integer#itself` example. To try
`Integer#abs2`, replace `rustyrb_features/integer_abs2/binding.rb` with this
conversion for signed 64-bit integers. The square must fit in that range.

```ruby
expression(:abs2, receiver: :int, returns: :int) do |n|
  %Q{(#{n}).checked_pow(2).expect("abs2 overflow")}
end
```

Put the behavior you expect in `rustyrb_features/integer_abs2/example.rb`.

```ruby
puts (-7).abs2
puts 0.abs2
puts 42.abs2
```

```sh
rustyrb feature check rustyrb_features/integer_abs2
rustyrb run --plugin ./rustyrb_features/integer_abs2/binding.rb rustyrb_features/integer_abs2/example.rb
```

The check runs the example under CRuby and as a compiled native program.
Both must succeed and print the same output. Expect `49`, `0` and `1764` on separate lines. Replace the last path with your own entry point to use the binding in your app. Changes to Ruby grammar or type inference still need
compiler work. [Open an issue](https://github.com/fkchang/rustyruby/issues)
if you're unsure where to start.

### Build a desktop component

With GPUI and SeaORM installed, generate a field adapter, edit its Rust
implementation and tests, then try the sample on macOS with Rust 1.100.1.

```sh
rustyrb new-gpui-kit-component priority_picker
rustyrb component demo components/priority_picker
rustyrb component check components/priority_picker
```

Inside your app's `desktop` block, use
`use_component :priority_picker, from: 'components/priority_picker'`.
See the [component guide](../packages/rustyruby-gpui/docs/contributing-components.md)
for other kinds and the native test contract.

### Send the same files upstream

Update the bundle README and examples, then review the file list in
`component.json`. Only check bundles you trust. Their code runs locally.

```sh
rustyrb makepr rustyrb_features/integer_abs2
# Or use the component directory
rustyrb makepr components/priority_picker
```

`makepr` runs the appropriate check and previews the files locally.
When you're happy with the result, sign in with `gh auth login` and
explicitly request a draft PR.

```sh
rustyrb makepr rustyrb_features/integer_abs2 --publish \
  --summary "Support Integer#abs2 when the square fits in a signed 64-bit integer"
```

This checks again, creates a temporary clone of upstream main, and commits
only the declared bundle files. It creates or uses your GitHub fork, pushes
a new branch and opens a draft PR against `fkchang/rustyruby`. The owner
pushes a new branch directly. Your app's remotes, history and staging area
stay local. Git needs a configured author. Without GitHub CLI, use
`rustyrb feature export PATH --out DIR` or `rustyrb component export PATH --out DIR`.

Prefer Rake? Add `require "rustyruby/tasks"` to your app's Rakefile. The
checkout includes these tasks. Use them in place of the CLI commands.

```sh
rake 'new:ruby_feature[integer_abs2]'
rake 'new:gpui_kit_component[priority_picker]'
rake 'makepr[rustyrb_features/integer_abs2]'
rake 'makepr[rustyrb_features/integer_abs2]' PUBLISH=1 SUMMARY="Describe the behavior and limits"
```
