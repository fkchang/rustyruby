# Kit badge with a text label

Use `column :name, as: :badge, tones: { Active: :info, Done: :success }` after declaring the table. Other values use the neutral tone.

From this bundle directory:

```sh
rustyrb component check .
rustyrb component demo .
rustyrb component export . --out /tmp/badge-contribution
```

Create a sample named Active or Done, then view it in the table.
