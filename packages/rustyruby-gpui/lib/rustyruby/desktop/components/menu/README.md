# Dropdown and context menu

The Kit dropdown opens from a menu button. The same bundle fills the native
context menu for a table row. The Ruby application names actions by their
registered IDs and the runtime supplies each item's current availability.

Use the sample's **Samples** menu to create and save a record. Right-click a
saved row to open it. Both menu surfaces resolve the action again on activation.

Run these commands from the bundle directory.

```sh
rustyrb component check .
rustyrb component demo .
rustyrb component export . --out /tmp/menu-contribution
```
