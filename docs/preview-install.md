# Install the RustyRuby 0.1.0.pre.1 preview

Use Ruby 3.4 with Bundler, a C compiler and Rust with Cargo. Run these
commands in the directory containing the nine preview gems, preferably
in a fresh Ruby environment. Only the first command uses RubyGems.org.
Cargo can download dependencies on the first build.

```sh
gem install --no-document 'reline:0.7.0' 'prism:1.9.0' 'csv:3.3.5'
gem install --local --no-document \
  rustyruby-0.1.0.pre.1.gem \
  rustyruby-process-stream-0.1.0.pre.1.gem \
  rustyruby-ratatui-0.1.0.pre.1.gem \
  rustyruby-ratcn-0.1.0.pre.1.gem \
  rustyruby-seaorm-0.1.0.pre.1.gem \
  rustyruby-gpui-0.1.0.pre.1.gem \
  rustyruby-topcoat-0.1.0.pre.1.gem \
  rustyruby-learn-0.1.0.pre.1.gem \
  rustyruby-resources-0.1.0.pre.1.gem
rustyrb --version
rustyrb setup --no-repl
rustyrb doctor
```

Try the compiler, then open the examples browser or University. Run
`rustyrb setup` if you also want the interactive REPL.

```sh
mkdir ruby-preview
cd ruby-preview
echo 'puts "  hello   SCOTT ".split().map(&:capitalize).join(" ")' > hello.rb
rustyrb run hello.rb
rustyrb examples --ui tui
rustyrb university --ui tui
```

The program should print `Hello Scott`. On macOS, use `--ui desktop` for
the native browser. For a three-interface project, run
`rustyrb-resource new tasks --example projects`, then `cd tasks` and
`rustyrb-resource generate`. See the included RESOURCES.md for launch commands,
or read the installed guide with the following command.

```sh
cat "$(gem contents rustyruby-resources | grep '/resources/README.md$')"
```
