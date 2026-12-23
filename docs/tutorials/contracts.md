# Type a Ruby method before writing its body

Start with [contracts.rb](../../examples/tutorials/contracts.rb). This lesson
needs Ruby 3.4+, Rust and the rbs 4.x gem. No terminal UI package is needed.
Run these commands in the checkout. Install the parser with
`gem install rbs -v '~> 4.0'` if necessary.

```sh
ruby examples/tutorials/contracts.rb
bin/rustyrb run examples/tutorials/contracts.rb
bin/rustyrb emit --pretty examples/tutorials/contracts.rb
```

The first two commands print the same five lines, `0`, `5`, `-1`, `0` and
`true`. Keep the emitted Rust open for the following exercises.

## 1. Decide what an empty input means

We want an integer total, including zero for an empty list. The list belongs
to the caller. Write those decisions above the method before filling in the body.

```ruby
# @rbs (Array[Integer]) -> Integer
# @rustyruby borrow: values
def total(values)
  values.sum
end

puts total([])
```

Find `rule_total`. Its parameter is a borrowed slice, `&[i64]`. The contract
supplies the element type even on the first call with no elements. In a copy
of the example change that call to `total(["5"])`. Run the compiler again.
It should point to the argument and report the expected and actual types.

Restore the input. Insert `saved = values` before the sum. The borrow check
rejects this alias because it cannot prove how the new name will be used.
Remove the alias. Remove the borrow line and inspect the Rust again. The
compiler can still choose a slice. The directive checks your design intent.

## 2. Distinguish zero from a missing score

```ruby
# @rbs (Hash[String, Integer], String) -> Integer?
def lookup(scores, name)
  scores[name]
end
```

Find `rule_lookup` and its `Option<i64>` result. The caller chooses a fallback
of -1. An empty hash takes that path, while an existing zero survives.
Try changing the return annotation to `Integer`. A lookup can miss, so the
return check fails. To promise an integer instead, use `scores.fetch(name, 0)`
and decide whether treating absence as zero suits the application.

## 3. Look for a copy inside a method

In `rule_named`, find `string_empty`. The expression
`!records.fetch(id, "").empty?` checks a string while it is still inside the
hash. It can release the borrow immediately. Returning that string or passing
a computed default needs different handling. The compiler chooses this
optimization without a directive.

## 4. Keep a counting table local

Open [the benchmark methods](../../experiments/ownership/kernels.rb) and run
`bin/rustyrb emit --pretty experiments/ownership/kernels.rb`. Look inside
`rule_scratch`. The Ruby method creates an integer table and returns only a
count. Because no caller sees the table, the compiler can use a Rust
`HashMap`. The expression `counts[key] = counts.fetch(key, 0) + 1` uses one
entry lookup with checked addition.

In a copy, add `other = counts` immediately after the table is created and
read the last count through `other.fetch(0, 0)`. Both names must see every
update. Inspect the function again. The compiler keeps the shared table
when an alias exists. Both versions should print the same result.

Next, look at the [multi-file counter](counter-files.md), where two terminal
interfaces use the same annotated Ruby helpers. See the
[application guide](../application-guide.md#design-types-and-ownership)
for the supported subset.
