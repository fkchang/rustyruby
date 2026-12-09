# Loco resource prototype

**Question:** Can Ruby routes and model declarations drive a generated Loco
controller? **Status:** Checkout-only scaffold prototype. **Reproduce:** Use
the preparation and verifier commands below. **Limits:** The generated
controller is specific to the posts schema, and setup installs extra native
tools; see the behavior and validation boundaries below.

## A Rails-style resource on Loco

[The posts example](posts.rb) declares the HTTP actions and a title validation in Ruby. Loco owns boot, migrations, and the SQLite entity. The adapter generates the controller for this particular schema. The presence rule runs on creates through the generated controller. Other ways of writing to the database bypass it.

```ruby
resources :posts, only: [:create, :show]

class Post < ApplicationRecord
  validates :title, presence: true
end
```

Inspect the generated Rust with `bin/ruby2rust loco-controller experiments/loco/posts.rb`. Run the experiment with Ruby 3.4+:

```sh
./experiments/loco/prepare
RUSTUP_TOOLCHAIN=1.94.0 ruby experiments/loco/verify_loco.rb target/loco/posts_reference
```

Preparation installs missing tools and generates a native Loco SQLite scaffold under `target/loco`. On systems already running a newer Rust toolchain, omit `RUSTUP_TOOLCHAIN=1.94.0`. The verifier compares the reference controller, the Ruby resource without validation, and the checked-in example. Each uses a disposable database. Launch the Ruby version with `PORT=5151 ./experiments/loco/run`. It keeps demo data in `target/loco/posts_demo.sqlite` across runs. The public endpoints are `POST /api/posts` with a JSON body such as `{"title":"First post"}`, and `GET /api/posts/{id}`. For the compiler checks alone, run `ruby experiments/loco/verify_loco.rb --ruby-only`.

### Edit a running Loco app

From the repo root, run `PORT=5151 bin/dev` with Ruby 3.4+ after the one-time `./experiments/loco/prepare`. This starts the split-file example. You can also pass an app directory to `bin/dev`. The split example has Ruby routes, a model, a controller, and a Phlex view. Loco supplies the posts migration.

To see the browser page, create a post and use the returned ID:

```sh
curl -s -H 'Content-Type: application/json' -d '{"title":"Ada & Bo"}' http://localhost:5151/api/posts
# For a response with id 1:
open http://localhost:5151/posts/1
```

`GET /api/posts/1` returns the same row as JSON. The browser route in [routes.rb](config/routes.rb) dispatches to [PostsController#show](app/controllers/posts_controller.rb), which loads the row and renders [PostPage](app/views/posts/show.rb). Change the heading in the view, save, and refresh the page after the restart. Inspect the generated controller and renderer with `bin/ruby2rust loco-controller experiments/loco`. This first HTML action supports lookup by ID and rendering a Phlex component with the post's title.

To try validation, create a blank post:

```sh
curl -i -H 'Content-Type: application/json' -d '{"title":""}' http://localhost:5151/api/posts
```

The example starts with validation off and returns 201. Uncomment `validates :title, presence: true` in [app/models/post.rb](app/models/post.rb), save, and repeat the request. The rebuilt server returns 422. Earlier posts remain accessible. Edit [config/routes.rb](config/routes.rb) to remove `:create` and the next build drops the POST route.

The watcher keeps the previous process serving while Cargo builds. A rejected Ruby edit reports the source file and line. A successful build restarts the process on the same port. Each app has its own build cache and development SQLite database under `target/loco/dev/`. Use Ctrl-C to stop.

Measure the edit loop on your machine with `ruby experiments/loco/verify_loco_dev.rb`. The spec edits a temporary app and times a real request across a restart. Use `--in-process` in environments that restrict sockets to exercise the same watcher, compiler, Loco router, and database over named pipes.

On one local Mac run with the socket-free transport and a fresh build directory, startup took 58.4 s. With the build cache warm, enabling the title validation took 2.8 s from save to the first 422 response. Removing it took 3.9 s to the first 201. Removing and restoring the create route took 3.3 s and 3.4 s respectively.
