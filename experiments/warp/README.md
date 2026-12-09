# Warp route plugin

**Question:** Can a small Ruby route declaration compile to a native Warp
filter? **Status:** Exploratory checkout plugin, covered by
`ruby experiments/warp/verify.rb`. **Reproduce:** Run the command below from the
repository root with Ruby, Rust, and Cargo installed. **Limits:** This adapter
handles a narrow GET route shape; it is not a general Sinatra compiler.

## Write a Sinatra-style route for Warp

```ruby
get '/hello/:name' do |name|
  "Hello, #{name}!"
end
```

```sh
bin/ruby2rust run --plugin ./experiments/warp/binding.rb experiments/warp/hello.rb
# In another terminal
curl 'http://127.0.0.1:4567/hello/Forrest'
```

The response body is `Hello, Forrest!`. The compiled executable uses Warp and Tokio and runs independently of Ruby. Set `PORT` to choose another port. To keep a binary, use `bin/ruby2rust build --plugin ./experiments/warp/binding.rb experiments/warp/hello.rb --out hello-server`.

The adapter supports GET routes, literal path segments, named string captures, and string responses. Block parameters receive captures in path order. Captures are percent-decoded once. UTF-8 decoding replaces invalid bytes. Routes are tried in declaration order and must consume the path. Route blocks can call Ruby-defined helpers. The example also runs under Sinatra 4.2.1. Both return the same greeting for an encoded name. Warp serves the greeting as plain text and returns 405 for POST on this GET route. Sinatra defaults to HTML and returns 404 for that POST. Sinatra's `params` hash, other HTTP verbs, JSON bodies, and middleware remain future work.

`ruby experiments/warp/verify.rb` compiles the emitted Rust and drives the generated filter with Warp's in-process HTTP request harness. This works without opening a listening socket.
