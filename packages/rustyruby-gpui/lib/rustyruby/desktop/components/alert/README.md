# Persistent Kit alert

Set `feedback :alert` to display application errors with a heading and message. The desktop SDK selects Alert by default.

From this bundle directory:

```sh
rustyrb component check .
rustyrb component demo .
rustyrb component export . --out /tmp/alert-contribution
```

Create a record without a name and try to save.
