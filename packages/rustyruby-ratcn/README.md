# rustyruby-ratcn

An optional RustyRuby gem for keyboard-driven Ratcn panels. Require
`rustyruby/ratcn` from a Bundler application to use `ratcn_panel`, `button`,
and `checkbox`. A mounted Ruby component returns an array of control
descriptions. Scoped `on_action` handlers own the app's state. Use a Ruby helper when
the control array spans multiple lines.

```ruby
require 'rustyruby/ratcn'

message = 'Ready'

def review_controls
  [button('review', 'Review')]
end

ratcn_panel do
  mount review_controls()
  text message
  on_action('review') { message = 'Review requested' }
end.run!
```

Search pickers accept a literal choice hash or a local String-to-String or
Symbol-to-String hash. Add `searchable :build, choices: { shared: 'Build shared' }`
to the panel and bind `on_action('build.shared')`. Multiple pickers keep their
own queries and selections. Escape clears the focused picker's search. Tab
and Shift-Tab move between controls, and Ctrl-C restores the terminal and
quits.

See the [standalone review example](../../examples/ratcn_review) for local
installation and a panel with mounted controls and two searches. This package
uses Ratcn 0.1.1 and Ratatui 0.30.2. Use it in its own compiled entry point and
keep Ratatui 0.29 bindings in a separate entry point.
