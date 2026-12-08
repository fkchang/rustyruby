# ruby2rust-process-stream

This gem supplies a generic streaming child process for compiled Ruby applications on macOS and Linux. It also supplies a CRuby implementation of the same builder and polling API. The caller chooses the executable, arguments, environment, and meaning of the output. This package contains no deployment commands or marker parser.

## API

```ruby
require "ruby2rust/process_stream"

def run_example
  command = ProcessStream.command("/usr/bin/printf").arg("hello\n")
  command = command.cwd("/tmp").env("MODE", "test").unset_env("BUNDLE_GEMFILE")
  stream = command.start
  finished = false
  until finished
    event = stream.poll
    if event.kind == "line"
      puts event.text
    elsif event.kind == "exit" || event.kind == "signal" || event.kind == "spawn_error"
      finished = true
    elsif event.kind == "read_error" || event.kind == "cleanup_error" || event.kind == "process_error"
      warn event.text
    end
  end
  stream.close
  0
end

run_example
```

`command(executable)` and each `arg(value)` take a separate String. There is no shell command string or interpolation. `cwd(directory)` sets the child's working directory. `env(name, value)` overrides one inherited variable; `unset_env(name)` removes one. Later calls for the same name win. The child always gets null stdin, so terminal keystrokes cannot reach it. `start` returns a handle even if setup fails, and its first `poll` then returns `spawn_error`. Multiple handles may run at once.

The native command builder is single-use: `start` consumes it. Create a fresh builder for each child. The CRuby implementation currently permits builder reuse, but portable callers should not rely on that difference.

`poll` is nonblocking and returns one event:

Call it from an existing paced event loop (for example, a terminal `poll_key` timeout) rather than spinning continuously while it returns `pending`. The minimal example above is intentionally short; a long-running UI should pace redraws independently.

| Kind | Meaning |
| --- | --- |
| `pending` | No event is ready now. |
| `line` | One merged stdout/stderr line, without trailing LF or CRLF. A final partial line is delivered. |
| `read_error` | Output could not be read to EOF; this includes the bounded cutoff when a descendant retains the pipe. |
| `cleanup_error` | An explicit cancel/close step could not confirm process-group cleanup. |
| `process_error` | The direct child status could not be observed or reaped cleanly. |
| `exit` | Direct child exited normally; `exit_code` is its actual code. |
| `signal` | Direct child died from a signal; `signal_number` is the actual signal. |
| `spawn_error` | Child launch or stream setup failed. If reader-thread setup failed after spawn, the text reports any bounded cleanup failure. |
| `closed` | The one terminal event was already delivered; no further stream events remain. |

Only `kind == "exit" && exit_code == 0` indicates a successful direct child exit. `exit_code` is `-1` for every other kind, including `signal`. `signal_number` is `-1` except on `signal`. A `read_error`, `cleanup_error`, or `process_error` must be considered independently even if a later `exit` reports zero. Buffered `line` and error events precede exactly one terminal `exit`, `signal`, or `spawn_error`; later polls return `closed`. A held pipe is cut off after a 500 ms drain grace, yielding `read_error` before terminal status. This bounds `poll` and prevents a never-ending pending state after the direct child exits.

`wait` blocks until and reaps the direct child; it leaves reader output queued for later `poll` calls. `cancel` intentionally sends TERM to the child-created POSIX process group, waits 500 ms, sends KILL if needed, and attempts to reap within another 500 ms. It can take about one second. `close` is idempotent and performs bounded cleanup; call it after the terminal event or when abandoning a handle. The native handle also attempts cleanup on drop without printing or panicking. If OS signaling is denied or a process cannot be reaped by the deadline, `cleanup_error` reports that limitation; bounded return is not proof of termination. `wait` itself is a deliberately blocking call and should not run inside a TUI redraw loop while a child is active.

The child is placed in a new process group. Group cancellation covers descendants that remain in that group, including when the direct child has exited but is not yet reaped. It cannot undo external work already submitted by the child or kill descendants that escaped the group. A caller should keep casual quit disabled during consequential work and treat intentional interrupt as failure, not rollback. After an explicit `wait` has reaped the group leader, later cancellation cannot safely target its old process-group ID. The CRuby implementation also reaps the leader when polling observes exit, so its late descendant cancellation guarantee is narrower than the native implementation.

Both child streams write to one OS pipe. The reader reports their observed byte order; independent buffering and writes larger than a pipe's atomic limit can interleave. Invalid UTF-8 bytes are replaced with U+FFFD. Output events use an unbounded in-memory queue to avoid pipe backpressure deadlock; a caller handling indefinitely large output must poll and apply its own retention limit. No output is silently discarded during ordinary child completion. A descendant-held pipe is the explicit exception and produces `read_error`.

## Installed-gem verification

For an ordinary app, build and install both local gems, then use a Gemfile containing `gem "ruby2rust-process-stream", "0.1.0"`. This example keeps the install outside the checkout:

```sh
RUBY=/Users/fkchang/.rvm/rubies/ruby-3.4.10/bin/ruby
mkdir -p /tmp/my-process-gems /tmp/my-process-app
$RUBY /Users/fkchang/.rvm/rubies/ruby-3.4.10/bin/gem build ruby2rust.gemspec --output /tmp/ruby2rust-0.0.1.gem
(cd packages/ruby2rust-process-stream && $RUBY /Users/fkchang/.rvm/rubies/ruby-3.4.10/bin/gem build ruby2rust-process-stream.gemspec --output /tmp/ruby2rust-process-stream-0.1.0.gem)
GEM_HOME=/tmp/my-process-gems GEM_PATH=/tmp/my-process-gems $RUBY -e 'require "rubygems/installer"; ARGV.each { |path| Gem::Installer.at(path, install_dir: ENV.fetch("GEM_HOME"), bin_dir: File.join(ENV.fetch("GEM_HOME"), "bin"), wrappers: true, ignore_dependencies: true).install }' /tmp/ruby2rust-0.0.1.gem /tmp/ruby2rust-process-stream-0.1.0.gem
cp examples/process_stream/{Gemfile,readme_example.rb} /tmp/my-process-app/
(cd /tmp/my-process-app && GEM_HOME=/tmp/my-process-gems GEM_PATH=/tmp/my-process-gems $RUBY -S bundle lock --local)
(cd /tmp/my-process-app && CARGO_NET_OFFLINE=true GEM_HOME=/tmp/my-process-gems GEM_PATH=/tmp/my-process-gems $RUBY /tmp/my-process-gems/bin/ruby2rust build readme_example.rb --out app && ./app)
```

The resulting executable prints `hello` and runs without Ruby. Cargo needs online access on the first build if its exact crates are not cached. From the repository root, the repeatable tests are:

```sh
CARGO_NET_OFFLINE=true ruby spec/verify_process_stream_package.rb
ruby packages/ruby2rust-process-stream/test/process_stream_test.rb
```

The verifier builds both gems, installs them in a disposable `GEM_HOME`, compiles independent consumers with only `require "ruby2rust/process_stream"`, and runs fake child processes. Set `R2R_PROCESS_WORK=/tmp/your-directory` to keep its artifacts. Its generated executable needs no Ruby. The compiler feature manifest inserts the native import; the application does not use `rust_import`, `--plugin`, or a special entry point. The feature uses cached `os_pipe =1.2.4` and `rustix =1.1.6` with `fs` and `process`, while generated programs retain `#![forbid(unsafe_code)]`.
