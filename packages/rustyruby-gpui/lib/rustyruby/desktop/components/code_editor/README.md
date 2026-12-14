# Ruby code editor

A native multiline editor for a string field. Ruby syntax colors update on
unsaved edits. This bundle enables GPUI Kit's Ruby grammar for applications
that select it.

```ruby
field :source, as: :code_editor, language: :ruby
field :scratch, as: :code_editor, language: :ruby, keymap: :emacs
```

The default is `keymap: :platform`. The Emacs profile adds bindings using
the same text keymap as RustyRuby University. Each editor retains its own
focus, undo history, and kill buffer. Revert loads the saved source and clears
undo history. During a locked editor operation, selection and copy remain
available.

From this directory, run `rustyrb component check .` for native tests or
`rustyrb component demo .` to try the sample.
