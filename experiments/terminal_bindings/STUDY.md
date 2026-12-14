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

For an installed-gem workflow, try the [standalone review app](../../examples/ratcn_review).
The experiment commands below load the same Ratcn binding and DSL from their
existing plugin paths.

## Run both versions

Use Ruby 3.4 with Prism, Cargo, and a Rust toolchain compatible with ratcn 0.1.1. Cargo downloads the dependencies on the first build. The panel uses Ratatui 0.30.2. The earlier tutorials use their own 0.29 adapter.

```sh
bin/rustyrb run --plugin ./experiments/terminal_bindings/bindings/ratcn.rb experiments/terminal_bindings/ratcn/direct.rb
bin/rustyrb run --plugin ./experiments/terminal_bindings/bindings/ratcn_stream_weaver.rb experiments/terminal_bindings/ratcn/stream_weaver.rb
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
bin/rustyrb run --plugin ./experiments/terminal_bindings/bindings/stream_weaver.rb experiments/terminal_bindings/component_sets/review.rb
bin/rustyrb run --plugin ./experiments/terminal_bindings/bindings/plain_stream_weaver_panel.rb experiments/terminal_bindings/component_sets/review.rb
```

Enter or Space increments the counter. Press `q` to exit. The portable surface in this experiment covers buttons and status text. The earlier ratcn-specific review panel also supports checkboxes. A higher-level component built entirely from portable primitives can run on either set.

## Filter review choices

Each `searchable` picker has its own query, selection, and list cursor.
Declare choices as a literal hash with stable symbol IDs or a local
String-to-String or Symbol-to-String hash. Use single-line labels. Selection
sends the picker ID and choice ID to the same `on_action` dispatcher as other
controls. Two pickers can both have a `:shared` choice and use separate handlers
such as `on_action('build.shared')` and `on_action('release.shared')`.

```ruby
status = 'Ready'

ratcn_panel do
  searchable :review, choices: { build: 'Build checks', release: 'Release plan' }
  text status

  on_action('review.release') { status = 'Reviewing Release plan' }
end.run!
```

```sh
bin/rustyrb run --plugin ./experiments/terminal_bindings/bindings/ratcn_stream_weaver.rb experiments/terminal_bindings/ratcn/searchable_review.rb
```

Type in the focused **Search choices** field to filter labels. Tab to the
results, move with Up and Down, and press Enter to choose a row. An empty
choice set shows **No records**. A filter with no results shows **No matches**.
Tab and Shift-Tab move between controls and pickers. Escape clears the query
for the focused picker. Its **Clear search** button runs the same action and
returns focus to that picker's input. Type `q` in the search field as usual. Press Ctrl-C to quit from any control. The `q` shortcut also
works when the focused control leaves that key unhandled.

Run the [two-picker demo](ratcn/multiple_searches.rb) to see independent
searches and a runtime choice update.

```sh
bin/rustyrb run --plugin ./experiments/terminal_bindings/bindings/ratcn_stream_weaver.rb experiments/terminal_bindings/ratcn/multiple_searches.rb
```

`disabled: [:reserve]` leaves that choice visible and skips it during keyboard
selection. The release picker reads its local hash at each redraw. Selecting
**Release shared** removes that choice from the hash and returns focus to the
release search field when only the disabled reserve remains.

## Verify the contract

```sh
ruby experiments/terminal_bindings/verify_ratcn.rb
```

This compiles the examples and drives them through a pseudo-terminal. It compares
the direct and DSL review cards, exercises forward and reverse focus, and checks
terminal restoration. It also covers keyboard filtering and choice dispatch,
empty results, both clear actions, and invalid search declarations. Mounting two
cards with conflicting IDs reports a diagnostic after cleanup.
