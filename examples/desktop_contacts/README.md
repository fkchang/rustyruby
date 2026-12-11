# Desktop Contacts

The Contacts editor now runs through the installed `rustyruby-gpui` package.
Install the [local gems](../../packages/rustyruby-gpui/README.md), then from here:

```sh
bundle install --local
bundle exec rustyrb app.rb
```

The app starts with an empty native SQLite database unless its title-derived
user-data location already exists. To reuse the earlier experiment database,
pass `-- --database /absolute/path/to/contacts.sqlite` after `app.rb`.
The schema is unchanged. No checkout-specific binding or launcher is required.
