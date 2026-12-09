# Run a child process

This example uses the installed `ruby2rust-process-stream` package. It starts
`/usr/bin/printf`, reads its output, and closes the process handle. From this
directory, with both `ruby2rust` and `ruby2rust-process-stream` installed:

```sh
bundle install
ruby2rust run readme_example.rb
ruby readme_example.rb
```

Both commands print `hello`. The code uses ordinary `require` and the local
Gemfile; no compiler plugin path or source checkout is needed. It assumes a
POSIX host with `/usr/bin/printf`. The [package guide](../../packages/ruby2rust-process-stream/README.md)
describes cancellation, errors, and additional process APIs. The broader
subprocess lifecycle probes live under `spec/fixtures/process_stream/` and are
exercised by `ruby spec/verify_process_stream_package.rb` from the repository root.
