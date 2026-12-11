# Desktop Projects and Tasks

This is the earlier two-model example using the installed desktop package.
Install the [local gems](../../packages/rustyruby-gpui/README.md), then from here:

```sh
bundle install --local
bundle exec rustyrb app.rb
```

Create and save a project before assigning a task to it. Existing experiment data
can be opened explicitly with `-- --database /absolute/path/to/projects.sqlite`
after `app.rb`. See [Project Desk](../project_desk/README.md) for the richer control
example, including searchable relationships and sortable tables.
