require "base64"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"

ROOT = File.expand_path("..", __dir__)
PACKAGE = File.join(ROOT, "packages/rustyruby-learn")
CLI = File.join(ROOT, "bin/rustyrb")
PROCESS_BINDING = File.join(ROOT, "packages/rustyruby-process-stream/rustyruby/bindings/process_stream.rb")
WORKSPACE_BINDING = File.join(PACKAGE, "rustyruby/bindings/learn_workspace.rb")
IDS = %w[uni-hello uni-collections uni-optional uni-result uni-parallel]

def assert(value, message)
  raise message unless value
end

Dir.mktmpdir("rustyruby-university-") do |directory|
  binary = File.join(directory, "learn-core")
  output, error, status = Open3.capture3(RbConfig.ruby, CLI, "build", "--plugin", PROCESS_BINDING,
    "--plugin", WORKSPACE_BINDING, File.join(PACKAGE, "core.rb"), "--out", binary)
  assert(status.success?, "native core build failed:\n#{output}#{error}")

  workspace = File.join(directory, "learner")
  invoke = lambda do |action, id = "", revision = "", payload = "", selected_workspace = workspace, compiler = CLI, stop = ""|
    Open3.capture3(binary, action, PACKAGE, id, compiler, selected_workspace, revision, payload, stop)
  end

  catalog, error, status = invoke.call("catalog", "university")
  assert(status.success? && error.empty? && catalog.start_with?("version\t2\n"),
    "University catalog missing: #{catalog}#{error}")
  assert(catalog.lines.grep(/^item\t/).map { |line| line.split("\t")[1] } == IDS,
    "University lesson order changed: #{catalog}")
  assert(catalog.lines.last == "progress\tuni-hello\t-\n", "empty course progress is wrong: #{catalog}")
  lines = catalog.lines
  IDS.each do |id|
    item = lines.index { |line| line.start_with?("item\t#{id}\t") }
    assert(item && lines[item].end_with?("\texercise\n") &&
      lines[item + 1] == "action\t#{id}\tverify\tVerify exercise\n" &&
      lines[item + 2] == "category\t#{id}\tGetting started\n",
      "University triplet is wrong for #{id}")
    lesson = lines[item + 3]&.chomp&.split("\t", -1)
    assert(lesson && lesson.length == 4 && lesson[0..1] == ["lesson", id] &&
      lesson[2].length <= 85 && lesson[3].length <= 85 &&
      !lesson[2].empty? && !lesson[3].empty?, "lesson guidance is malformed for #{id}")
  end

  token_dir = Dir.mktmpdir("rustyruby-learn-stop-")
  File.write(File.join(token_dir, ".owned"), "rustyruby-learn-stop-v2\n")
  token = File.join(token_dir, "stop")
  begin
    payload = File.join(directory, "draft.rb")
    cases = {
      "uni-hello" => ["Agent Mira opens vault 7\n", ->(source) { source.sub('"Rook"', '"Mira"') }],
      "uni-collections" => ["Vault load: 35\n", ->(source) { source.sub("weights.fetch(0)", "weights.sum") }],
      "uni-optional" => ["Alarm recorded: true\n", ->(source) { source.sub("alarm.nil?", "!alarm.nil?") }],
      "uni-result" => ["Vault code: 50\n", ->(source) { source.sub("vault_code(0)", "vault_code(5)") }],
      "uni-parallel" => ["west clear, north clear, east clear\n",
        ->(source) { source.sub('"pending"', '"#{door} clear"') }]
    }
    originals = IDS.to_h do |id|
      [id, File.binread(File.join(PACKAGE, "examples", "#{id.tr('-', '_')}.rb"))]
    end
    completed = []
    IDS.each_with_index do |id, index|
      expected, solve = cases.fetch(id)
      opened, error, status = invoke.call("open", id)
      revision = opened[/^revision\t([0-9a-f]{64})$/, 1]
      encoded = opened[/^source64\t(.+)$/, 1]
      assert(status.success? && error.empty? && revision && encoded &&
        Base64.strict_decode64(encoded) == originals.fetch(id) &&
        Base64.strict_decode64(opened[/^expected64\t(.+)$/, 1]) == expected &&
        opened.include?("instruction\t"), "open failed for #{id}: #{opened}#{error}")

      failed, error, status = invoke.call("verify", id, revision, "", workspace, CLI, token)
      assert(status.success? && error.empty? && failed.include?("result\tfailed\t0\n") &&
        failed.include?("progress\t#{id}\t#{completed.empty? ? '-' : completed.join(',')}\n"),
        "unchanged starter passed or progress moved for #{id}: #{failed}#{error}")
      File.binwrite(payload, solve.call(originals.fetch(id)))
      saved, error, status = invoke.call("save", id, revision, payload)
      saved_revision = saved[/^saved\t([0-9a-f]{64})$/, 1]
      assert(status.success? && error.empty? && saved_revision, "solution save failed for #{id}: #{saved}#{error}")
      passed, error, status = invoke.call("verify", id, saved_revision, "", workspace, CLI, token)
      completed << id
      next_id = IDS[index + 1] || "-"
      expected_progress = "progress\t#{next_id}\t#{completed.join(',')}\n"
      assert(status.success? && error.empty? &&
        passed.include?("expected64\t#{Base64.strict_encode64(expected)}\n") &&
        passed.include?("actual64\t#{Base64.strict_encode64(expected)}\n") &&
        passed.include?(expected_progress) &&
        passed.index(expected_progress) < passed.index("result\tpassed\t0\n"),
        "solution or progress failed for #{id}: #{passed}#{error}")
      resumed, error, status = invoke.call("catalog", "university")
      assert(status.success? && error.empty? && resumed.lines.last == expected_progress,
        "relaunch did not resume after #{id}: #{resumed}#{error}")
      reset, error, status = invoke.call("reset", id, saved_revision)
      assert(status.success? && error.empty? && reset.include?("saved\t"), "reset failed after #{id}")
      retained, _, _ = invoke.call("catalog", "university")
      assert(retained.lines.last == expected_progress, "code reset erased milestone #{id}")
    end
    IDS.each do |id|
      assert(File.binread(File.join(PACKAGE, "examples", "#{id.tr('-', '_')}.rb")) == originals.fetch(id),
        "shipped #{id} changed")
    end
    no_workspace, _, status = invoke.call("catalog", "university", "", "", "")
    assert(!status.success? && no_workspace.include?("error\tworkspace path required"),
      "University catalog accepted no workspace")
    reopened, _, status = invoke.call("open", "uni-hello")
    assert(status.success?, "completed lesson did not reopen")
    failed_compiler = File.join(directory, "failing-compiler")
    File.write(failed_compiler, "#!/bin/sh\nexit 7\n")
    FileUtils.chmod(0o755, failed_compiler)
    failure, _, status = invoke.call("verify", "uni-hello",
      reopened[/^revision\t([0-9a-f]{64})$/, 1], "", workspace, failed_compiler, token)
    all_done = "progress\t-\t#{IDS.join(',')}\n"
    assert(status.success? && failure.include?(all_done) &&
      failure.index(all_done) < failure.index("result\tfailed\t7\n"),
      "failed compiler lost University progress record: #{failure}")
    other, _, status = invoke.call("catalog", "university", "", "", File.join(directory, "other"))
    assert(status.success? && other.lines.last == "progress\tuni-hello\t-\n",
      "another workspace inherited completions")

    race_workspace = File.join(directory, "race")
    revisions = {}
    IDS.first(2).each do |id|
      opened, _, status = invoke.call("open", id, "", "", race_workspace)
      assert(status.success?, "race copy open failed for #{id}")
      revision = opened[/^revision\t([0-9a-f]{64})$/, 1]
      File.binwrite(payload, cases.fetch(id)[1].call(originals.fetch(id)))
      saved, _, status = invoke.call("save", id, revision, payload, race_workspace)
      assert(status.success?, "race copy save failed for #{id}")
      revisions[id] = saved[/^saved\t([0-9a-f]{64})$/, 1]
    end
    fake = File.join(directory, "race-compiler")
    File.write(fake, <<~'SH')
      #!/bin/sh
      sleep 0.1
      case "$2" in
        */uni_hello.rb) printf 'Agent Mira opens vault 7\n' ;;
        */uni_collections.rb) printf 'Vault load: 35\n' ;;
        *) exit 7 ;;
      esac
    SH
    FileUtils.chmod(0o755, fake)
    jobs = IDS.first(2).map do |id|
      Thread.new { invoke.call("verify", id, revisions.fetch(id), "", race_workspace, fake, token) }
    end
    jobs.each do |job|
      result, error, status = job.value
      assert(status.success? && error.empty? && result.include?("result\tpassed\t0\n"),
        "concurrent verification failed: #{result}#{error}")
    end
    raced, _, status = invoke.call("catalog", "university", "", "", race_workspace)
    assert(status.success? && raced.lines.last ==
      "progress\tuni-optional\tuni-hello,uni-collections\n",
      "concurrent completion lost a milestone: #{raced}")

    corrupt_workspace = File.join(directory, "corrupt")
    FileUtils.mkdir_p(corrupt_workspace)
    progress_file = File.join(corrupt_workspace, ".rustyruby-university-progress")
    File.write(progress_file, "uni-unknown\n")
    File.write("#{progress_file}.rustyruby-owned", "rustyruby-learn-copy-v2\n")
    corrupt, _, status = invoke.call("catalog", "university", "", "", corrupt_workspace)
    assert(!status.success? && corrupt.include?("error\tinvalid university progress") &&
      File.read(progress_file) == "uni-unknown\n", "malformed progress was trusted or changed")
    outside = File.join(directory, "outside")
    File.write(outside, "keep")
    File.unlink(progress_file)
    File.symlink(outside, progress_file)
    escaped, _, status = invoke.call("catalog", "university", "", "", corrupt_workspace)
    assert(!status.success? && escaped.include?("error\t") && File.read(outside) == "keep",
      "symlinked progress escaped workspace")
    invalid, _, status = invoke.call("open", "uni-../hello")
    assert(!status.success? && invalid.include?("error\tunknown example"), "malformed lesson ID accepted")
  ensure
    File.delete(token) if File.exist?(token)
    File.delete(File.join(token_dir, ".owned"))
    Dir.rmdir(token_dir)
  end
end

puts "University native course and progress passed."
