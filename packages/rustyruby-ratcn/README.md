# rustyruby-ratcn

An optional RustyRuby gem for interactive Ratcn panels. Require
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

Use `text_lines message` when a string contains several lines. Each line
occupies one row in the scrollable panel.

Search pickers accept a literal choice hash or a local String-to-String or
Symbol-to-String hash. Add `searchable :build, choices: { shared: 'Build shared' }`
to the panel and bind `on_action('build.shared')`. Multiple pickers keep their
own queries and selections. Escape clears the focused picker's search. Tab
and Shift-Tab move between controls, and Ctrl-C restores the terminal and
quits.

Add a single-line input with a bound Ruby local.

```ruby
name = ''
message = 'Ready'

ratcn_panel do
  input :name, value: name, placeholder: 'Your name', submit: 'send'
  on_action('send') { message = "Reviewed #{name}" }
  text message
end.run!
```

Initialize the local as a String before declaring the panel. `value:` reads
and writes that local. Enter invokes the optional `submit:` action, which
can also be used by a mounted button. An assignment in a Ruby handler updates
the field. Cursor movement, redraws, and resize preserve your editing position.
See the standalone form for validation and confirmed clearing.

For a multiline field, use
`textarea :note, value: note, rows: 4, placeholder: 'Review note'`. It binds
the same kind of Ruby local. Enter inserts a newline. Use a mounted button
for submission so pressing Enter works consistently across terminals.
Tab and Shift-Tab move between controls. The field wraps long lines and
keeps its cursor visible while editing. Its height defaults to four rows
and shrinks to fit a short terminal. Programmatic text accepts newlines
and tabs. Other control characters raise a diagnostic.

Use `confirm_dialog` to intercept a button or choice action. Bind the
dialog outcomes with `on_action`.

```ruby
confirm_dialog :release, on: 'release.shared',
  title: 'Accept release?', description: 'Remove it from the review queue.'
on_action('release.confirm') { message = 'Release accepted' }
on_action('release.cancel') { message = 'Release cancelled' }
```

Declare the dialog and handlers inside the panel. Each dialog needs a separate
ID and trigger. Cancel starts focused. Tab and Shift-Tab stay inside the dialog,
Escape cancels, and closing it returns focus to the control that opened it.
If confirmation removes a selected row and its list becomes unavailable, focus
returns to that picker's search field.

Panels scroll automatically when their content exceeds the terminal height.
Tab and Shift-Tab keep the focused control in view, including across a resize.
Page Up and Page Down scroll the panel when the focused widget leaves those
keys unhandled. If paging clips an action, the first activation key reveals
it and a second press runs it. Result lists size to the terminal and scroll
their own cursor. Dialogs stay in the visible terminal while the panel is
behind them.

Scrollable content is limited to 262,144 logical cells and 65,535 rows, using
the current terminal width. Larger panels report an error after restoring the
terminal.

In a terminal with mouse reporting, primary clicks activate buttons, toggle
checkboxes, focus search inputs, and choose visible, enabled results. Click
**Cancel** or **Confirm** to answer a dialog. Keyboard controls still work.

A table uses records supplied by the Ruby app. Each record exposes a unique
`id` and an accessor for each declared column. The selected ID is a String.
The block receives a candidate row ID on Enter or click. Assign that ID to
the bound local when the application accepts the selection. Arrow keys move
the table cursor independently of that accepted ID.

```ruby
table :name, :role, :hours, id: :crew, records: crew, selected: active, numeric: [:hours] do |row_id|
  active = row_id
end
```

Use Left and Right to choose a column and lowercase `s` to sort it. Alt-1
through Alt-9 also sort the corresponding column when the terminal sends
those keys. Numeric columns compare signed integers. The [Crew Roster example](../../examples/ratcn_roster)
uses the accepted member ID for an edit form with validation, Save, and Revert.

See the [standalone review example](../../examples/ratcn_review) for local
installation and a panel with mounted controls and two searches. This package
uses Ratcn 0.1.1 and Ratatui 0.30.2. Use it in its own compiled entry point and
keep Ratatui 0.29 bindings in a separate entry point.
