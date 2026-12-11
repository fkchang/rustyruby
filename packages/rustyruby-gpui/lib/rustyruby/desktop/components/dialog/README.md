# Kit confirmation dialog

Set `import_csv Sample, review_dialog: true` to use this adapter for import review. The adapter receives a title, contents, and confirm/cancel actions from the runtime.

From this bundle directory:

```sh
rustyrb component check .
rustyrb component demo .
rustyrb component export . --out /tmp/dialog-contribution
```

Pick a CSV with a name header and at least one data row.
