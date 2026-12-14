# Text editing shortcuts

Choose the keymap independently for each plain text, multiline, or code editor field.

```ruby
field :title
field :notes, multiline: true, keymap: :emacs
field :source, as: :code_editor, language: :ruby, keymap: :emacs
```

The default, `:platform`, keeps GPUI Kit's usual selection, clipboard,
undo and search shortcuts. For example, Ctrl-A selects all on Windows and
Linux. On macOS, ⌘A selects all and Ctrl-A moves to the start of the line.

On macOS, Ctrl-B/F moves by character, Ctrl-P/N by line, and Option-B/F by
word. Ctrl-A/E moves to the start or end of a line. Ctrl-H and Ctrl-D delete
backward and forward. Option-D deletes the next word. Ctrl-T transposes
characters and Ctrl-O opens a line in multiline fields.

Ctrl-K cuts to the end of the line, or cuts the newline at line end.
Ctrl-Y pastes the field's last cut. Each field keeps one cut, separate
from the system clipboard used by ⌘X, ⌘C and ⌘V.

The `:emacs` option adds Ctrl-U to cut back to the start of the line and
Ctrl-W to cut the previous whitespace-delimited word. On other platforms it
also enables the Mac-style Control and Alt movement and editing keys above
while the field has focus. This overrides some platform shortcuts in that
field, including Ctrl-A, Ctrl-F and Ctrl-Y. Leave `:platform` selected to
keep Select All, Find and Redo on those keys.
