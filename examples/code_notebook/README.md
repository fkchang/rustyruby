# Code Notebook

A single-model desktop notebook for storing Ruby snippets. The browser lists
saved snippets and opens the selected record in a resizable editor pane.

Install `rustyruby` and `rustyruby-gpui` built from the same updated checkout,
along with `rustyruby-seaorm`. The compiler needs support for the code editor's
opt-in Cargo feature. Use Ruby 3.4 or newer and the Rust toolchain pinned here.
Run from this directory.

```sh
bundle install --local
bundle exec rustyrb app.rb
```

Choose **New snippet**, give it a title, and enter Ruby source. Highlighting
updates as you type. **Save** stores the source as text. **Revert** restores
the saved text. The notebook does not evaluate snippets.

The example uses platform shortcuts. Add `keymap: :emacs` to the source field
to use the extended Emacs bindings also available in RustyRuby University.
