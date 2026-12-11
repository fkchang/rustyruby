# Command palette

The palette opens a modal with GPUI Kit's searchable Command list. The application
supplies action labels, shortcuts, and current availability. Enter runs the
selected enabled action. Escape dismisses the palette and restores the previous focus.

Run these commands from the bundle directory.

```sh
rustyrb component check .
rustyrb component demo .
rustyrb component export . --out /tmp/command-palette-contribution
```

In the sample, press Command-K on macOS or Control-K elsewhere and search for
**New sample**.
