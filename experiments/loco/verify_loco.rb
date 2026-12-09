require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../../lib/ruby2rust/loco"

module LocoChecks
  ROOT = File.expand_path("../..", __dir__)
  ROUTES = "resources :posts, only: [:create, :show]\n"

  def self.command!(*args, chdir: nil, env: {})
    options = chdir ? {chdir: chdir} : {}
    out, err, status = Open3.capture3(env, *args, **options)
    raise "#{args.join(' ')} failed (#{status.exitstatus}):\n#{out}\n#{err}" unless status.success?
    out + err
  end

  def self.syntax_checks
    [__FILE__, File.join(ROOT, "lib/ruby2rust/loco.rb"),
      File.join(ROOT, "experiments/loco/config/routes.rb"),
      File.join(ROOT, "experiments/loco/app/models/post.rb")].each do |path|
      command!(RbConfig.ruby, "-c", path)
    end
    Dir.mktmpdir("ruby2rust-loco-source") do |dir|
      file = File.join(dir, "posts.rb")
      File.write(file, ROUTES)
      command!(RbConfig.ruby, "-c", file)
      plain = Ruby2Rust::Loco.controller(file)
      FileUtils.cp(File.join(ROOT, "experiments/loco/posts.rb"), file)
      command!(RbConfig.ruby, "-c", file)
      guarded = Ruby2Rust::Loco.controller(file)
      raise "Loco validation did not change emitted Rust" if plain == guarded
      raise "Loco adapter did not emit create/show routes" unless
        plain.include?('post(create)') && plain.include?('get(get_one)')
      File.write(file, "resources :posts, only: [:show]\n")
      show_only = Ruby2Rust::Loco.controller(file)
      raise "Loco adapter retained the removed create route" if show_only.include?("post(create)")
      File.write(file, "resources :posts, only: [:create, :show]\nunknown_route :posts\n")
      begin
        Ruby2Rust::Loco.controller(file)
      rescue Ruby2Rust::Unsupported => e
        raise "missing line diagnostic for invalid Ruby source: #{e.message}" unless e.message.include?("#{file}:2:")
      else
        raise "Loco adapter accepted unsupported top-level Ruby"
      end
    end
    project_checks
    page_diagnostics
    puts "Loco Ruby syntax, controller emission, project discovery, and validation toggle passed."
  end

  def self.project_checks
    example = File.join(ROOT, "experiments/loco")
    Dir.mktmpdir("ruby2rust-loco-project") do |dir|
      routes = File.join(dir, "config/routes.rb")
      model = File.join(dir, "app/models/post.rb")
      FileUtils.mkdir_p(File.dirname(routes))
      FileUtils.mkdir_p(File.dirname(model))
      File.write(routes, ROUTES)
      FileUtils.cp(File.join(example, "app/models/post.rb"), model)
      plain = Ruby2Rust::Loco.project_controller(dir)
      raise "example project unexpectedly validates titles" if plain.include?("UNPROCESSABLE_ENTITY")
      raise "project differs from single-file routes" unless plain == Ruby2Rust::Loco.controller(routes)

      File.write(model, File.read(model).sub("# validates", "validates"))
      guarded = Ruby2Rust::Loco.project_controller(dir)
      raise "project validation not emitted" unless guarded.include?("UNPROCESSABLE_ENTITY")
      File.delete(model)
      raise "optional Post model was required" unless Ruby2Rust::Loco.project_controller(dir) == plain

      assert_unsupported(model, 1) do
        File.write(model, "resources :posts, only: [:show]\n")
        Ruby2Rust::Loco.project_controller(dir)
      end
      File.write(model, "class Post < ApplicationRecord\n  validates :title, presence: false\nend\n")
      assert_unsupported(model, 2) { Ruby2Rust::Loco.project_controller(dir) }
      File.delete(model)
      File.write(routes, "class Post < ApplicationRecord\nend\n")
      assert_unsupported(routes, 1) { Ruby2Rust::Loco.project_controller(dir) }
      File.write(routes, ROUTES)
      extra = File.join(dir, "app/models/other.rb")
      File.write(extra, "class Other; end\n")
      assert_unsupported(extra, 1) { Ruby2Rust::Loco.project_controller(dir) }
      File.delete(extra)
      extra = File.join(dir, "config/initializers/extra.rb")
      FileUtils.mkdir_p(File.dirname(extra))
      File.write(extra, "configure :posts\n")
      assert_unsupported(extra, 1) { Ruby2Rust::Loco.project_controller(dir) }
      File.delete(extra)
      File.write(routes, "resources :posts, only: [:show]\nresources :posts, only: [\n")
      assert_unsupported(routes, 2) { Ruby2Rust::Loco.project_controller(dir) }
      File.delete(routes)
      assert_unsupported(routes, 1) { Ruby2Rust::Loco.project_controller(dir) }
    end
  end

  def self.page_diagnostics
    example = File.join(ROOT, "experiments/loco")
    Dir.mktmpdir("ruby2rust-post-page") do |dir|
      FileUtils.cp_r(%w[config app].map { |name| File.join(example, name) }, dir)
      controller = File.join(dir, "app/controllers/posts_controller.rb")
      view = File.join(dir, "app/views/posts/show.rb")
      original = File.read(controller)
      line = original.lines.index { |text| text.include?("Post.find") } + 1
      File.write(controller, original.sub("params[:id]", "params[:slug]"))
      assert_unsupported(controller, line) { Ruby2Rust::Loco.project_controller(dir) }
      File.write(controller, original)
      original = File.read(view)
      line = original.lines.index { |text| text.include?("@post.title") } + 1
      File.write(view, original.sub("@post.title", "@post.unknown"))
      assert_unsupported(view, line) { Ruby2Rust::Loco.project_controller(dir) }
      File.delete(view)
      assert_unsupported(view, 1) { Ruby2Rust::Loco.project_controller(dir) }
      File.write(File.join(dir, "config/routes.rb"), ROUTES)
      raise "removed HTML route still mounted" if Ruby2Rust::Loco.project_controller(dir).include?("get(show_page)")
    end
  end

  def self.assert_unsupported(path, line)
    yield
    raise "accepted unsupported source at #{path}:#{line}"
  rescue Ruby2Rust::Unsupported => e
    raise "wrong diagnostic: #{e.message}" unless e.message.include?("#{path}:#{line}:")
  end

  # Copy only project inputs, never its target tree or live SQLite databases.
  def self.copy_project(source, dest)
    FileUtils.mkdir_p(dest)
    Dir.children(source).each do |name|
      next if %w[target .git .loco].include?(name)
      next if name.end_with?(".db", ".db-shm", ".db-wal", ".sqlite", ".sqlite3")
      from = File.join(source, name)
      raise "scaffold contains a symlink: #{from}" if File.symlink?(from)
      FileUtils.cp_r(from, dest)
    end
  end

  def self.check_project!(path)
    %w[Cargo.toml src/app.rs src/controllers/posts.rs src/models/_entities/posts.rs config/test.yaml].each do |relative|
      raise "generated SQLite posts scaffold missing #{relative}: #{path}" unless
        File.file?(File.join(path, relative))
    end
    config = File.read(File.join(path, "config/test.yaml"))
    raise "expected SQLite test configuration" unless config.include?("sqlite")
  end

  def self.crate_name(path)
    toml = File.read(File.join(path, "Cargo.toml"))
    package = toml[/^\[package\]\s*(.*?)(?=^\[|\z)/m, 1]
    raise "missing Cargo package name" unless package
    name = package[/\bname\s*=\s*"([^"]+)"/, 1]
    raise "missing Cargo package name" unless name
    name.tr("-", "_")
  end

  def self.run_requests(path, target_dir, validated: false)
    crate = crate_name(path)
    source = File.read(File.join(__dir__, "loco_requests.rs")).gsub("APP_CRATE", crate)
    File.write(File.join(path, "src/bin/ruby2rust_loco.rs"), source)
    manifest = File.join(path, "Cargo.toml")
    unless File.read(manifest).include?("[dependencies.tower]")
      File.open(manifest, "a") { |f| f.puts "", "[dependencies.tower]", 'version = "0.5"', 'features = ["util"]' }
    end
    args = ["cargo", "run", "--quiet", "--bin", "ruby2rust_loco"]
    args.push("--", "--validated") if validated
    output = command!(*args, chdir: path, env: {"CARGO_TARGET_DIR" => target_dir,
      "DATABASE_URL" => "sqlite://ruby2rust_test.sqlite?mode=rwc"})
    line = output.lines.find { |s| s.include?("R2R_LOCO_RESULT=") }
    raise "Loco request test did not report results:\n#{output}" unless line
    JSON.parse(line.split("R2R_LOCO_RESULT=", 2).last)
  end

  def self.verify(scaffold)
    check_project!(scaffold)
    syntax_checks
    Dir.mktmpdir("ruby2rust-loco-check") do |base|
      target = ENV.fetch("CARGO_TARGET_DIR", File.join(ROOT, "target/loco/build"))
      reference = File.join(base, "reference")
      generated = File.join(base, "generated")
      copy_project(scaffold, reference)
      copy_project(scaffold, generated)
      reference_result = run_requests(reference, target)
      source = File.join(base, "posts.rb")
      File.write(source, ROUTES)
      File.write(File.join(generated, "src/controllers/posts.rs"), Ruby2Rust::Loco.controller(source))
      plain_result = run_requests(generated, target)
      raise "Ruby controller differed from scaffold: #{plain_result} vs #{reference_result}" unless
        plain_result == reference_result

      FileUtils.cp(File.join(ROOT, "experiments/loco/posts.rb"), source)
      File.write(File.join(generated, "src/controllers/posts.rs"), Ruby2Rust::Loco.controller(source))
      guarded_result = run_requests(generated, target, validated: true)
      expected = plain_result.merge("blank_statuses" => [422, 422], "persisted_delta" => 1)
      raise "Ruby validation altered normal requests: #{guarded_result} vs #{expected}" unless
        guarded_result == expected

      project = File.join(base, "project")
      FileUtils.mkdir_p(project)
      FileUtils.cp_r(%w[config app].map { |name| File.join(ROOT, "experiments/loco", name) }, project)
      model = File.join(project, "app/models/post.rb")
      File.write(File.join(generated, "src/controllers/posts.rs"), Ruby2Rust::Loco.project_controller(project))
      split_result = run_requests(generated, target)
      raise "split project differed from scaffold: #{split_result} vs #{reference_result}" unless
        split_result == reference_result
      File.write(model, File.read(model).sub("# validates", "validates"))
      File.write(File.join(generated, "src/controllers/posts.rs"), Ruby2Rust::Loco.project_controller(project))
      split_guarded_result = run_requests(generated, target, validated: true)
      raise "split project validation differed: #{split_guarded_result} vs #{expected}" unless
        split_guarded_result == expected
    end
    puts "Loco scaffold and Ruby controller matched for create, persisted show, and missing ID; blank titles were rejected without persistence."
  end
end

if $PROGRAM_NAME == __FILE__
  if ARGV == ["--ruby-only"]
    LocoChecks.syntax_checks
  else
    scaffold = ARGV.fetch(0) { abort "usage: ruby spec/verify_loco.rb PATH_TO_GENERATED_SQLITE_SCAFFOLD [or --ruby-only]" }
    LocoChecks.verify(File.expand_path(scaffold))
  end
end
