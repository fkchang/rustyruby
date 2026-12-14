# Empty state

The Kit Empty adapter presents a title, optional description and content, and
an optional guarded action. The application chooses when to show it.

Launch the sample with a fresh database. Its empty table offers **New sample**.
The same adapter can explain an empty search or an inactive editor.

Run these commands from the bundle directory.

```sh
rustyrb component check .
rustyrb component demo .
rustyrb component export . --out /tmp/empty-contribution
```
