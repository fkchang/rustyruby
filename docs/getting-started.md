# Getting started with RustyRuby

[← RustyRuby](../README.org) · [Illustrated field guides](field-guides/README.md)

RustyRuby supports a [statically checked subset of Ruby](differences-from-ruby.md).
Use **Ruby 3.4+** on macOS or Linux with a C compiler and linker. On macOS,
install the Command Line Tools with `xcode-select --install` if needed.

**Preview status.** Until the gems are published, [try the GitHub checkout](#try-rustyruby-from-github)
or [install the local preview archives](preview-install.md).

## Install the RubyGems prerelease

Once the prerelease is on RubyGems, install the compiler and choose your tools.

```sh
gem install rustyruby --pre
rustyrb setup
rustyrb doctor
```

Press Enter to review **[Nobu](nobu.md)**, the full collection.
It includes Examples, University, and tools for building terminal, desktop
and web apps. Pick **The Specialist** for just the compiler, tests and REPL,
or **À la carte** to select add-ons. To install the collection directly,
use `gem install rustyruby-nobu --pre` instead of the first command.

Setup checks the Rust toolchain and offers to install missing tools.
Use `rustyrb setup --no-repl` for compilation alone or
`rustyrb setup --with learn --no-repl` for terminal learning without Evcxr.
The first native build can take several minutes. See
[build caches](installed-workflow.md#native-build-caches) for reuse and cleanup.

## Try RustyRuby from GitHub

```sh
git clone https://github.com/fkchang/rustyruby.git
cd rustyruby
bin/rustyrb setup --no-repl
bin/rustyrb university
```

Use `bin/rustyrb` in place of `rustyrb` from the checkout. The learning
tools are included. Press **h** for a hint, **v** to verify and **q** to quit.

## See the Rust behind the Ruby

Open `rustyrb examples` with the learning tools installed. Choose **Look up
the crew**, press **g** to see generated Rust and **Tab** to edit the Ruby.
Follow the highlighted statement across panes. Remove `&.upcase`, leave
edit mode with **Esc** and refresh with **G**. Which call to `map` disappeared?

For the native browser on macOS, install Rust 1.100.1 with
`rustup toolchain install 1.100.1 --profile minimal` and use
`rustyrb examples --ui desktop` with GPUI installed.

## Try a Data record

Open **Data records** in the examples browser under **Ruby idioms**.
[Scott Deming’s example](../packages/rustyruby-learn/examples/data_records.rb)
uses a keyword constructor, default values and `with` to promote a crew
member while keeping the original badge. Try the same file under both runtimes.

```sh
ruby examples/programs/data_records.rb
bin/rustyrb run examples/programs/data_records.rb
```

See the [record rules](differences-from-ruby.md#method-arguments-and-records)
for mutable Structs, optional fields and unsupported operations.

## Start with one file

```sh
printf 'puts "hello"\n' > hello.rb
rustyrb build hello.rb
./hello
```

`rustyrb build` prints the executable path; `./hello` prints `hello`. The binary
runs without Ruby. The first native build may take longer than later builds.
Use `rustyrb build --force hello.rb` to replace it after an edit, or
`rustyrb run hello.rb` to compile and run in one step.

## Test the first idea

RustyRuby's spec-style DSL compiles `describe` and `it` examples to Rust's native
test harness. It needs no Minitest gem when run with `rustyrb test`:

```sh
mkdir -p test
cat > test/first_spec.rb <<'RUBY'
describe "Addition" do
  it "adds two numbers" do
    _(2 + 3).must_equal 5
  end
end
RUBY
rustyrb test test/first_spec.rb
```

The default reporter prints `Addition`, `adds two numbers`, then
`1 example, 0 failures`. A failing expectation exits nonzero and shows its Ruby
source line. See the [first-test walkthrough](installed-workflow.md#first-native-spec)
for limits and the optional Minitest-compatible forms.

## Run a program

From the project root with Ruby 3.4 active:

```sh
ruby examples/programs/scores.rb 72 91 85
rustyrb run examples/programs/scores.rb -- 72 91 85
rustyrb explain examples/programs/scores.rb:2
rustyrb build --release examples/programs/scores.rb
./scores 72 91 85
```

CRuby, `rustyrb run`, and the built executable all print `91`.
Use `--out PATH` to choose the binary path and `--force` to replace a prior build.
The call to `first_at_least(scores, 80)` supplies enough information to infer
the helper’s input types. The generated function borrows the integer slice
and returns an optional integer. `explain` shows the Ruby line, the
corresponding Rust, and the reason for borrowing. To read the full native
program or compile it yourself, run `rustyrb emit examples/programs/scores.rb > scores.rs`.

Program mode accepts UTF-8 command-line arguments and uses signed 64-bit
integers. Source string literals currently support printable ASCII. CRuby can represent larger integers. The executable reports a range
error when a parsed value exceeds the native type’s bounds. Generated Rust
locations are mapped at line granularity. Invalid ASCII argument diagnostics
are tested against CRuby 3.4.10. Quoting of invalid non-ASCII input can differ
from CRuby under a UTF-8 locale.

See the [public example index](../examples/README.md) for the runnable set. Run
`ruby spec/verify.rb` for the program and library checks.

## Try the Ruby Koans

Run `ruby koans/verify.rb` to compare the same Minitest lessons under CRuby and compiled Rust, and exercise the vote report and [team availability CLI](../examples/team_strength_percentage/README.md). The [chapter guide](../koans/README.md) includes exercises and an installed-gem walkthrough.
