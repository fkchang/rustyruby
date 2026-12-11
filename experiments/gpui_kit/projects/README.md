# Projects & Tasks

This is the second-app proof for the [shared editor DSL](../editor/README.md).
Its application source consists only of [app.rb](app.rb) and
[schema.rb](schema.rb). No Rust application code, custom binding, or app-specific
builder is needed.

```sh
ruby experiments/gpui_kit/editor/launch.rb experiments/gpui_kit/projects
```

Create and save a project. Switch the sidebar to Tasks, create a task, choose its
project, enter a title and integer priority, and save. The same runtime supplies
validation, dirty tracking, Revert, tab identity, menus and protected Close/Quit.

`field :project` is inferred from `belongs_to :project`. It persists the project's
ID and follows name changes. Projects and tasks with the same numeric ID remain
separate editor sessions. A new project must be saved before it can be selected.

Data stays in `target/gpui-projects/projects.sqlite`; the launcher initializes
only a missing database and does not migrate existing data. See the shared guide
for toolchain requirements, tests and current limitations.
