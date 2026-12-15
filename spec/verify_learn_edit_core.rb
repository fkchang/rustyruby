require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require "timeout"

ROOT = File.expand_path("..", __dir__)
PACKAGE = File.join(ROOT, "packages/rustyruby-learn")
CLI = File.join(ROOT, "bin/rustyrb")
PROCESS_BINDING = File.join(ROOT, "packages/rustyruby-process-stream/rustyruby/bindings/process_stream.rb")
WORKSPACE_BINDING = File.join(PACKAGE, "rustyruby/bindings/learn_workspace.rb")

def expect(value, message)
  raise message unless value
end

Dir.mktmpdir("learn-edit-core-") do |directory|
  binary = File.join(directory, "learn-core")
  output, error, status = Open3.capture3(RbConfig.ruby, CLI, "build", "--plugin", PROCESS_BINDING,
    "--plugin", WORKSPACE_BINDING, File.join(PACKAGE, "core.rb"), "--out", binary)
  expect(status.success?, "core build failed:\n#{output}#{error}")

  workspace = File.join(directory, "workspace")
  control_source = File.join(directory, "control.rb")
  File.write(control_source, <<~'RUBY')
    rust_import "base64::LearnWorkspace", as: :LearnWorkspace
    verb = ARGV.fetch(0, "")
    path = ARGV.fetch(1, "")
    if verb == "create"
      puts LearnWorkspace.create_stop_token
    elsif verb == "request"
      puts LearnWorkspace.request_stop(path)
    elsif verb == "cleanup"
      LearnWorkspace.cleanup_stop_token(path)
    elsif verb == "stage"
      puts LearnWorkspace.stage("café\tこんにちは\n")
    elsif verb == "cleanup-stage"
      LearnWorkspace.cleanup_stage(path)
    end
  RUBY
  control = File.join(directory, "learn-control")
  output, error, status = Open3.capture3(RbConfig.ruby, CLI, "build", "--plugin", WORKSPACE_BINDING,
    control_source, "--out", control)
  expect(status.success?, "native control build failed:\n#{output}#{error}")
  token, _, status = Open3.capture3(control, "create")
  token = token.strip
  expect(status.success? && token.end_with?("/stop") && !File.exist?(token),
    "native stop token creation failed: #{token}")
  at_exit { FileUtils.remove_entry(File.dirname(token)) if File.exist?(File.dirname(token)) }
  stage, _, status = Open3.capture3(control, "stage")
  stage = stage.strip
  expect(status.success? && File.binread(stage) == "café\tこんにちは\n".b,
    "native source staging changed bytes")
  Open3.capture3(control, "cleanup-stage", stage)
  expect(!File.exist?(stage), "native staging cleanup failed")
  invoke = lambda do |action, id = "", compiler = CLI, revision = "", payload = ""|
    Open3.capture3(binary, action, PACKAGE, id, compiler, workspace, revision, payload, token)
  end

  catalog, error, status = invoke.call("catalog")
  expect(status.success? && error.empty? && catalog.start_with?("version\t2\n"),
    "v2 catalog unavailable: #{catalog.inspect} #{error}")
  expect(catalog.include?("item\thello-exercise\t") &&
         catalog.include?("action\thello-exercise\tverify\tVerify exercise\n") &&
         !catalog.include?("action\thello\tverify"), "catalog actions are wrong")
  expected_items = %w[hello transform native-spec hello-exercise aggregation optional results parallel raw-spec interop]
  # Hello and aggregation already have browser variants. Numbers and scores take CLI arguments.
  programs = Dir.children(File.join(ROOT, "examples/programs")).grep(/\.rb$/) -
    %w[hello.rb aggregation.rb numbers.rb scores.rb]
  idioms = programs.map { |file| File.basename(file, ".rb").tr("_", "-") }
  catalog_ids = catalog.lines.grep(/^item\t/).map { |line| line.split("\t")[1] }
  expect(catalog_ids.take(expected_items.size) == expected_items &&
    catalog_ids.drop(expected_items.size).sort == idioms.sort,
    "catalog IDs or order changed: #{catalog}")
  {
    "aggregation" => "Collection totals",
    "raw-spec" => "Test a Rust function",
    "interop" => "Format with itoa"
  }.each do |example_id, title|
    expect(catalog.include?("item\t#{example_id}\t#{title}\t"),
      "catalog title mismatches lesson #{example_id}: #{catalog}")
  end
  categories = {
    "hello" => "Start here", "transform" => "Start here",
    "native-spec" => "Start here", "hello-exercise" => "Start here",
    "aggregation" => "Everyday Ruby", "optional" => "Everyday Ruby",
    "results" => "Everyday Ruby", "parallel" => "Everyday Ruby",
    "raw-spec" => "Rust interop", "interop" => "Rust interop"
  }
  idioms.each { |id| categories[id] = "Ruby idioms" }
  catalog_ids.each do |example_id|
    action_line = catalog.lines.index { |line| line.start_with?("action\t#{example_id}\t") }
    expect(action_line && catalog.lines[action_line + 1] == "category\t#{example_id}\t#{categories.fetch(example_id)}\n",
      "category must follow action for #{example_id}: #{catalog}")
  end

  original = File.binread(File.join(PACKAGE, "examples/hello.rb"))
  opened, _, status = invoke.call("open", "hello")
  expect(status.success?, "open failed: #{opened}")
  revision = opened[/^revision\t([0-9a-f]{64})$/, 1]
  source64 = opened[/^source64\t(.+)$/, 1]
  require "base64"
  expect(revision && Base64.strict_decode64(source64) == original, "open changed fixture bytes")
  copy = File.join(workspace, "hello.rb")
  expect(File.binread(copy) == original, "copy differs from original")

  preview = lambda do |id, source, record = "rust64"|
    draft = File.join(directory, "unsaved draft.rb")
    File.write(draft, source)
    output, error, status = Open3.capture3(binary, "rust", PACKAGE, id, CLI, workspace, "", draft, "")
    version, result, line_map, extra = output.lines(chomp: true)
    key, encoded = result.to_s.split("\t", 2)
    expect(status.success? && error.empty? && version == "version\t2" && !extra && key == record,
      "preview failed: #{output[0, 200]} #{error}")
    text = Base64.strict_decode64(encoded).force_encoding("UTF-8")
    if record == "rust64"
      expect(line_map&.match?(/\Alinemap\t\d+:\d+:\d+(,\d+:\d+:\d+)*\z/), "missing source map")
      last = 0
      line_map.delete_prefix("linemap\t").split(",").each do |range|
        ruby, first, finish = range.split(":").map(&:to_i)
        expect(ruby.between?(1, source.lines.size) && first > last && finish.between?(first, text.lines.size),
          "invalid mapping #{range}")
        last = finish
      end
    else
      expect(!line_map, "diagnostics must not have a source map")
    end
    text
  end
  marker = File.join(directory, "should-not-run")
  rust = preview.call("hello", "File.write(#{marker.inspect}, \"draft-only\")\n")
  expect(rust.include?("fn main()") && rust.include?("draft-only") && !File.exist?(marker),
    "preview must lower the current draft without running it")
  problem = preview.call("hello", "puts 1\nvalue = )\n", "diagnostic64")
  expect(problem.include?("hello.rb:2") && !problem.include?("unsaved draft.rb"), "wrong preview location: #{problem}")
  expect(preview.call("uni-hello", "puts \"Unverified\"").include?("Unverified"), "course preview failed")
  raw_spec = File.read(File.join(PACKAGE, "examples/raw_spec.rb"))
  test_source = preview.call("raw-spec", raw_spec)
  expect(test_source.include?("#[test]") && test_source.include?("r2r_vault_double"), "missing native test or plugin")
  expect(File.binread(copy) == original && !File.exist?(File.join(workspace, ".rustyruby-university-progress")),
    "preview changed a learner copy or course progress")
  too_big = File.join(directory, "too_big.rb")
  File.write(too_big, "x" * 65_537)
  output, _, status = invoke.call("rust", "hello", CLI, "", too_big)
  expect(status.exitstatus == 2 && output.include?("source exceeds"), "oversized preview input accepted")

  unrelated = File.join(workspace, "personal-notes.txt")
  File.write(unrelated, "keep me")

  edited = "# café\tこんにちは\nputs \"Edited\"\n\n"
  payload = File.join(directory, "payload.rb")
  File.binwrite(payload, edited)
  saved, _, status = invoke.call("save", "hello", CLI, revision, payload)
  expect(status.success? && saved.include?("saved\t"), "save failed: #{saved}")
  newer = saved[/^saved\t([0-9a-f]{64})$/, 1]
  expect(newer && File.binread(copy) == edited.b && File.binread(File.join(PACKAGE, "examples/hello.rb")) == original,
    "save changed wrong bytes")

  conflict, _, status = invoke.call("save", "hello", CLI, revision, payload)
  expect(!status.success? && conflict.include?("conflict\t#{newer}\n") && File.binread(copy) == edited.b,
    "stale save changed copy")
  reopened, _, status = invoke.call("open", "hello")
  expect(status.success? && Base64.strict_decode64(reopened[/^source64\t(.+)$/, 1]) == edited.b,
    "open lost UTF-8/tabs/multiline")

  reset, _, status = invoke.call("reset", "hello", CLI, newer)
  expect(status.success? && reset.include?("saved\t") && File.binread(copy) == original,
    "reset failed: #{reset}")
  expect(File.binread(File.join(PACKAGE, "examples/hello.rb")) == original &&
    File.read(unrelated) == "keep me", "reset changed fixture or unrelated file")
  File.binwrite(payload, "puts \"Stale after reset\"\n")
  stale_after_reset, _, status = invoke.call("save", "hello", CLI, revision, payload)
  expect(!status.success? && stale_after_reset.include?("conflict\t") && File.binread(copy) == original,
    "edit-reset cycle reused an old revision")

  reset_revision = reset[/^saved\t([0-9a-f]{64})$/, 1]
  File.binwrite(payload, "puts \"Draft run\"\n")
  saved, _, status = invoke.call("save", "hello", CLI, reset_revision, payload)
  expect(status.success?, "run draft save failed: #{saved}")
  no_snapshot, _, status = invoke.call("run", "hello")
  expect(!status.success? && no_snapshot.include?("error\trevision required"),
    "Run accepted no stable revision: #{no_snapshot}")
  run, _, status = invoke.call("run", "hello", CLI, saved[/^saved\t([0-9a-f]{64})$/, 1])
  expect(status.success? && run.include?("output\tDraft run\n") && run.include?("result\tpassed\t0\n"),
    "Run did not use saved copy: #{run}")

  fake = File.join(directory, "fake-compiler")
  File.write(fake, <<~'SH')
    #!/bin/sh
    sleep 0.3
    cat "$2"
  SH
  FileUtils.chmod(0o755, fake)
  earlier = saved[/^saved\t([0-9a-f]{64})$/, 1]
  Open3.popen3(binary, "run", PACKAGE, "hello", fake, workspace, earlier, "", token) do |stdin, stdout, stderr, wait|
    stdin.close
    expect(Timeout.timeout(5) { stdout.gets } == "version\t2\n", "snapshot protocol missing")
    expect(Timeout.timeout(5) { stdout.gets } == "started\trun\thello\n", "snapshot job not started")
    File.binwrite(payload, "puts \"Newer edit\"\n")
    saved, _, status = invoke.call("save", "hello", CLI, earlier, payload)
    expect(status.success?, "concurrent save failed: #{saved}")
    finished = Timeout.timeout(5) { stdout.read }
    expect(wait.value.success? && finished.include?("output\tputs \"Draft run\"\n") &&
      !finished.include?("Newer edit"), "Run substituted a newer edit: #{finished} #{stderr.read}")
  end
  stale_run, _, status = invoke.call("run", "hello", fake, earlier)
  expect(!status.success? && stale_run.include?("conflict\t"), "stale run started: #{stale_run}")

  File.binwrite(payload, "\xFF".b)
  invalid_utf8, _, status = invoke.call("save", "hello", CLI, saved[/^saved\t([0-9a-f]{64})$/, 1], payload)
  expect(!status.success? && invalid_utf8.include?("error\tsource must be UTF-8") &&
    File.binread(copy) == "puts \"Newer edit\"\n", "invalid UTF-8 altered copy")
  File.binwrite(payload, "x" * 65_537)
  oversized, _, status = invoke.call("save", "hello", CLI, saved[/^saved\t([0-9a-f]{64})$/, 1], payload)
  expect(!status.success? && oversized.include?("error\tsource exceeds 65536 bytes") &&
    File.binread(copy) == "puts \"Newer edit\"\n", "oversized source altered copy")

  File.write(fake, <<~'SH')
    #!/bin/sh
    sleep 30 &
    wait
  SH
  latest = saved[/^saved\t([0-9a-f]{64})$/, 1]
  Open3.popen3(binary, "run", PACKAGE, "hello", fake, workspace, latest, "", token) do |stdin, stdout, stderr, wait|
    stdin.close
    expect(Timeout.timeout(5) { stdout.gets } == "version\t2\n", "Stop protocol missing")
    expect(Timeout.timeout(5) { stdout.gets } == "started\trun\thello\n", "Stop job not started")
    request, _, request_status = Open3.capture3(control, "request", token)
    expect(request_status.success? && request == "stopped\n", "native Stop request failed")
    stopped = Timeout.timeout(5) { stdout.read }
    expect(wait.value.success? && stopped.include?("result\tcancelled\t"), "Stop did not cancel: #{stopped} #{stderr.read}")
  end
  File.unlink(token)
  timed, _, status = Open3.capture3({"R2R_LEARN_JOB_TIMEOUT_MS" => "100"}, binary,
    "run", PACKAGE, "hello", fake, workspace, latest, "", token)
  expect(status.success? && timed.include?("result\ttimed_out\t"),
    "deadline did not cancel: #{timed}")

  exercise, _, status = invoke.call("open", "hello-exercise")
  expect(status.success? && exercise.include?("instruction\tChange the greeting") &&
    Base64.strict_decode64(exercise[/^expected64\t(.+)$/, 1]) == "Hello, RustyRuby!\n",
    "exercise goal missing: #{exercise}")
  exercise_revision = exercise[/^revision\t([0-9a-f]{64})$/, 1]
  failed, _, status = invoke.call("verify", "hello-exercise", CLI, exercise_revision)
  expect(status.success? && failed.include?("result\tfailed\t0\n") &&
    Base64.strict_decode64(failed[/^actual64\t(.+)$/, 1]) == "Hello, learner!\n",
    "default exercise passed or lost actual: #{failed}")
  File.binwrite(payload, "puts \"Hello, RustyRuby!\"\n")
  saved, _, status = invoke.call("save", "hello-exercise", CLI, exercise_revision, payload)
  expect(status.success?, "exercise save failed: #{saved}")
  passed, _, status = invoke.call("verify", "hello-exercise", CLI, saved[/^saved\t([0-9a-f]{64})$/, 1])
  expect(status.success? && passed.include?("result\tpassed\t0\n") &&
    Base64.strict_decode64(passed[/^actual64\t(.+)$/, 1]) == "Hello, RustyRuby!\n",
    "correct exercise did not pass: #{passed}")

  spec_open, _, status = invoke.call("open", "native-spec")
  expect(status.success?, "spec open failed")
  specs, _, status = invoke.call("run-specs", "native-spec", CLI, spec_open[/^revision\t([0-9a-f]{64})$/, 1])
  expect(status.success? && specs.include?("output\tNative arithmetic\n") &&
    specs.include?("output\t  adds two values\n") && specs.include?("result\tpassed\t0\n"),
    "Run specs failed: #{specs}")
  unavailable, _, status = invoke.call("verify", "native-spec")
  expect(!status.success? && unavailable.include?("error\taction unavailable for example"),
    "spec offered exercise verification")

  marker_file = File.join(directory, "compiler-started")
  File.write(fake, "#!/bin/sh\nprintf 'start' >> '#{marker_file}'\n")
  FileUtils.chmod(0o755, fake)
  failed_save, _, status = invoke.call("save", "hello", fake, "0" * 64, payload)
  expect(!status.success? && failed_save.include?("conflict\t") && !File.exist?(marker_file),
    "failed save launched compiler")
  File.write(fake, "#!/bin/sh\nprintf 'Hello, RustyRuby!\\n'\nexit 7\n")
  nonzero, _, status = invoke.call("verify", "hello-exercise", fake, saved[/^saved\t([0-9a-f]{64})$/, 1])
  expect(status.success? && nonzero.include?("result\tfailed\t7\n"),
    "nonzero exercise passed")

  File.binwrite(payload, "puts (\n")
  current_revision = saved[/^saved\t([0-9a-f]{64})$/, 1]
  bad, _, status = invoke.call("save", "hello-exercise", CLI, current_revision, payload)
  expect(status.success?, "syntax error source save failed: #{bad}")
  diagnostic, _, status = invoke.call("verify", "hello-exercise", CLI, bad[/^saved\t([0-9a-f]{64})$/, 1])
  expect(status.success? && diagnostic.include?("result\tfailed\t") &&
    diagnostic.match?(/hello_exercise\.rb:1(?::|\b)/), "compiler diagnostic lost learner source line: #{diagnostic}")
  File.write(fake, "#!/bin/sh\nexit 1\n")
  10.times { invoke.call("verify", "hello-exercise", fake, bad[/^saved\t([0-9a-f]{64})$/, 1]) }
  snapshots = Dir.children(File.join(workspace, ".rustyruby-runs")).map do |name|
    File.join(workspace, ".rustyruby-runs", name)
  end
  expect(snapshots.length <= 8 && snapshots.all? { |path| File.file?(File.join(path, ".finished")) },
    "failed snapshots were not bounded")

  transform_open, _, status = invoke.call("open", "transform")
  expect(status.success?, "transform open failed")
  transform_copy = File.join(workspace, "transform.rb")
  outside = File.join(directory, "outside.rb")
  File.write(outside, "outside")
  File.unlink(transform_copy)
  File.symlink(outside, transform_copy)
  escaped, _, status = invoke.call("reset", "transform", CLI,
    transform_open[/^revision\t([0-9a-f]{64})$/, 1])
  expect(!status.success? && escaped.include?("error\t") && File.read(outside) == "outside",
    "symlinked copy escaped workspace")
  alias_path = File.join(directory, "workspace-alias")
  File.symlink(workspace, alias_path)
  alias_open, _, status = Open3.capture3(binary, "open", PACKAGE, "native-spec", CLI,
    alias_path, "", "", token)
  expect(status.success? && alias_open.include?("revision\t"),
    "caller-selected workspace alias was rejected")

  invalid_stop, _, status = Open3.capture3(control, "request", outside)
  expect(status.success? && invalid_stop.start_with?("error\t") && File.read(outside) == "outside",
    "Stop helper wrote outside its owned token")
  token2, _, status = Open3.capture3(control, "create")
  token2 = token2.strip
  expect(status.success?, "second token creation failed")
  marker2 = File.join(File.dirname(token2), ".owned")
  File.unlink(marker2)
  File.symlink(outside, marker2)
  symlink_stop, _, status = Open3.capture3(control, "request", token2)
  expect(status.success? && symlink_stop.start_with?("error\t") &&
    !File.exist?(token2) && File.read(outside) == "outside",
    "symlinked token marker was trusted")
  File.unlink(marker2)
  File.write(marker2, "rustyruby-learn-stop-v2\n")
  Open3.capture3(control, "cleanup", token2)

  invalid, _, status = invoke.call("open", "../hello")
  expect(!status.success? && invalid.include?("error\tunknown example"), "traversal ID accepted")
  marker = File.join(workspace, "hello.rb.rustyruby-owned")
  File.unlink(marker)
  blocked, _, status = invoke.call("reset", "hello", CLI, saved[/^saved\t([0-9a-f]{64})$/, 1])
  expect(!status.success? && blocked.include?("error\t") && File.binread(copy) == "puts \"Newer edit\"\n",
    "unmarked copy was overwritten")
  Open3.capture3(control, "cleanup", token)
  expect(!File.exist?(File.dirname(token)), "native stop token cleanup failed")
end

puts "Editable compiled learning core copy, revision, transport and safety passed."
