# Loaded by isolate.rb only after applying the macOS sandbox.
output = $stdout.dup
$stdout.reopen($stderr)
adapter = StreamWeaver::Adapter::AlpineJS.new(url_prefix: '/inert', mode: :websocket, inert: true)
fragment = StreamWeaver::Canvas::Fragment.render($stdin.read, adapter: adapter, path: 'ui')
output.write(JSON.generate(html: fragment.html))
