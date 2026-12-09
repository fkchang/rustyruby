# Compose a review panel with ratcn

The panel below combines two instances of the same component. Each has a checkbox and a review button. A single status row displays which button fired.

```ruby
ratcn_panel do
  mount review_card('build', 'Build', build)
  mount review_card('release', 'Release', release)
  text status

  on_action('build.approved') { build = !build }
  on_action('release.approved') { release = !release }
  on_action('build.review') { status = 'Reviewing Build' }
  on_action('release.review') { status = 'Reviewing Release' }
end.run!
```

## Run both versions

Use Ruby 3.4 with Prism, Cargo, and a Rust toolchain compatible with ratcn 0.1.1. Cargo downloads the dependencies on the first build. The panel uses Ratatui 0.30.2. The earlier tutorials use their own 0.29 adapter.

```sh
bin/ruby2rust run --plugin ./experiments/terminal_bindings/bindings/ratcn.rb experiments/terminal_bindings/ratcn/direct.rb
bin/ruby2rust run --plugin ./experiments/terminal_bindings/bindings/ratcn_stream_weaver.rb experiments/terminal_bindings/ratcn/stream_weaver.rb
```

Press Space to toggle Build. Press Tab, then Enter to review Build. Tab again and toggle Release independently. Shift-Tab moves focus backward. Press `q` or Ctrl-C to exit.

## Write a composite in Ruby

```ruby
def review_card(id, title, approved)
  [
    checkbox("#{id}.approved", "#{title} approved", approved),
    button("#{id}.review", "Review #{title}")
  ]
end
```

The card is an ordinary Ruby method returning control descriptions. The two builder methods construct Ruby data records, so you can require and test the card with CRuby. The direct port iterates those records and calls the typed native adapter. The DSL's `mount` performs that iteration. A new composite built from these primitives needs no compiler changes. A new native primitive needs an adapter.

The application entry points measure 245 tokens in direct Ruby and 115 in the DSL with the same counting method as the [tutorial comparison](../../docs/tutorials/README.md). Both reuse the same 104 tokens of Ruby card and control definitions. Including those shared definitions gives 349 and 219 tokens respectively.

Each control ID must be stable and unique within the panel. Including the card ID gives Build and Release distinct event destinations even when labels change. The adapter supplies a focus state to ratcn, translates terminal keys, and forwards ratcn events to Ruby action handlers. Ruby owns the two booleans and the status message. Clipped rows leave the active component surface on the next redraw. This first panel uses a vertical layout and keyboard input. Mouse routing, dialogs, scrolling, and nested focus scopes are outside its current surface.

[Shared card](ratcn/review_card.rb) · [Direct Ruby](ratcn/direct.rb) · [StreamWeaver-style Ruby](ratcn/stream_weaver.rb) · [Upstream ratcn](https://github.com/kristoferlund/ratcn)

## Swap the component set

The [one-button app](component_sets/review.rb) calls a Ruby-defined component by name. The public event is scoped to that call's `id:`.

```ruby
panel do
  review_button 'Release', id: :release do
    on(:review_requested) { reviews = reviews + 1 }
  end
  text "Reviews: #{reviews}"
end.run!
```

The [component definition](component_sets/review_button.rb) assembles its UI from the shared button builder:

```ruby
def review_button(title)
  [button('review_requested', "Review #{title}")]
end
```

The Ruby method's name is its declaration. Inside a panel, a component call places the controls it returns. In ordinary Ruby the method returns data. The first argument to the button builder names the event the component exposes for that button. Two review buttons can both emit `:review_requested`, and each instance invokes its own callback. A bare primitive uses `button 'Review Release', id: :release` with an `on(:press)` handler.

Choose the component set at build time with the plugin. The default panel adapter uses ratcn's native Button. The other adapter draws the button with a Ratatui Paragraph and handles keyboard activation. Both use the same panel compiler and application file.

```sh
bin/ruby2rust run --plugin ./experiments/terminal_bindings/bindings/stream_weaver.rb experiments/terminal_bindings/component_sets/review.rb
bin/ruby2rust run --plugin ./experiments/terminal_bindings/bindings/plain_stream_weaver_panel.rb experiments/terminal_bindings/component_sets/review.rb
```

Enter or Space increments the counter. Press `q` to exit. The portable surface in this experiment covers buttons and status text. The earlier ratcn-specific review panel also supports checkboxes. A higher-level component built entirely from portable primitives can run on either set.

## Verify the contract

```sh
ruby experiments/terminal_bindings/verify_ratcn.rb
```

This compiles both programs, drives them through a pseudo-terminal, and compares the visible states. The spec exercises both checkboxes and buttons, forward and reverse focus, and terminal restoration. It also mounts two cards with conflicting IDs and verifies that the app reports the error after cleanup.
