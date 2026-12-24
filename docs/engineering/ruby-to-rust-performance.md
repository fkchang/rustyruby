# Where did the time go when we compiled Ruby to Rust?

How much does it cost to preserve Ruby behavior in generated Rust? We
started by asking whether more type information would help. Then we found
a line that copied 4 KiB just to answer a yes-or-no question.

**The most useful question turned out to be who needs to keep the value.**
The compiler already knew it was a String. Once it could see that the
caller only needed a Boolean, it could leave the String in the hash.

## 1. Test the type hypothesis

We wrote [five Ruby methods](../../experiments/ownership/kernels.rb),
added inline RBS signatures and compiled them again with the comments
removed. All five signatures matched inference. The two versions produced
byte-identical Rust. Integer addition already took two `i64` values and
array summation already borrowed a slice.

The annotations still earn their keep. Given a first call of `total([])`,
the compiler needs to know what the empty array will contain.

```ruby
# @rbs (Array[Integer]) -> Integer
# @rustyruby borrow: values
def total(values)
  values.sum
end

puts total([])
```

The first comment supplies the missing type. The second asks the compiler
to verify read-only use. Remove the second comment and this method still
takes a borrowed slice. Try the [contracts lesson](../tutorials/contracts.md)
to see what happens when the code contradicts either declaration.

## 2. Find the copies

```ruby
def present(table, key)
  !table.fetch(key, "").empty?
end
```

The original implementation cloned the stored String on a hit. The revised
implementation borrows the entry for the duration of `empty?`. Returning
the String itself would require a different lifetime decision.

A second opportunity came from a histogram. The method created an integer
hash, updated counts and returned one count. Nobody could observe the
table's identity or insertion order. That allowed an ordinary local Rust
`HashMap` and one entry lookup for the increment. Introducing an alias
makes the compiler keep shared storage.

[Commit `e9bf072`](https://github.com/fkchang/rustyruby/commit/e9bf0729f727159fd073aa3c358fcd214d9de272)
contains the compiler changes, contract checks and benchmark. These are
median nanoseconds per call from the [before](../../experiments/ownership/repeat.csv)
and [after](../../experiments/ownership/optimized.csv) runs. The last column
is the handwritten Rust measured alongside the new compiler output.

| Operation | Before | After | Handwritten Rust |
| --- | ---: | ---: | ---: |
| Check a literal prefix | 17.38 | 1.27 | 1.30 |
| Check a 16-byte hash value | 29.74 | 9.04 | 7.85 |
| Check a 4 KiB hash value | 92.94 | 8.99 | 7.80 |
| Count 1,024 items in 16 buckets | 19,119 | 7,552 | 7,543 |

Notice how little the two lookup times differ after the change. Increasing
the size of the stored value no longer requires copying more bytes. The
[ownership study](../../experiments/ownership/README.md) also preserves the
handwritten intermediate experiments that helped isolate that cost.

## 3. Check what concurrent callers can observe

A deployment replay occasionally failed to find a worker's start message.
We reproduced the failure by pausing both workers between printing their
message and printing its newline. Both workers ran. The output looked like
this instead of two separate lines.

```text
Starting billingStarting marketing

```

The original failure log did not retain stdout, so the reproduction
establishes a failure mechanism without proving the cause of that first run.

- [`ad0a662`](https://github.com/fkchang/rustyruby/commit/ad0a662baf4cc677fd2a7aaf8d29d056a4dddf6a)
  kept the message and newline together and made replay failures report
  the runtime and captured output.
- [`b1a64e8`](https://github.com/fkchang/rustyruby/commit/b1a64e82c28f9a56bf9cb9aee4a4db3a7e3dcd47)
  extended that guarantee to whole output calls. It also released stdin
  before running a block, so a nested read could proceed, and added
  diagnostics for values that cannot cross worker boundaries.

The two bugs called for opposite changes to lock duration. Keep a complete
write together. Release the input lock before handing control to Ruby.
The [concurrency review](../compiler-guide.md#concurrency-review) records
the regression tests and the [file guidance](../differences-from-ruby.md#parallel-workers-and-shared-files)
explains why competing file writers still need coordination.
