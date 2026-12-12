require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"

root = File.expand_path("..", __dir__)
package = File.join(root, "packages/rustyruby-learn")
core = File.join(package, "core.rb")
binding = File.join(root, "packages/rustyruby-process-stream/rustyruby/bindings/process_stream.rb")
cli = File.join(root, "bin/rustyrb")

def expect(condition, message)
  raise message unless condition
end

Dir.mktmpdir("rustyruby-learn-core-") do |directory|
  binary = File.join(directory, "learn-core")
  output, error, status = Open3.capture3(RbConfig.ruby, cli, "build", "--plugin", binding,
                                         core, "--out", binary)
  expect(status.success?, "core build failed:\n#{output}#{error}")

  invoke = lambda do |action, id = "", compiler = cli|
    Open3.capture3(binary, action, package, id, compiler)
  end

  catalog, error, status = invoke.call("catalog")
  expect(status.success? && error.empty?, "catalog failed: #{error}")
  expect(catalog.lines == [
    "item\thello\tHello\trun\n",
    "item\ttransform\tCollection transformation\trun\n",
    "item\tnative-spec\tNative describe/it spec\tspec\n"
  ], "unexpected catalog: #{catalog.inspect}")

  selected, _, status = invoke.call("select", "transform")
  expect(status.success? && selected == "selected\ttransform\n", "selection failed")
  invalid, _, status = invoke.call("select", "../transform")
  expect(!status.success? && invalid == "error\tunknown example\n", "invalid ID accepted")
  invalid, _, status = invoke.call("run", "hello\tbad")
  expect(!status.success? && invalid == "error\tunknown example\n", "malformed ID accepted")
  invalid, _, status = invoke.call("select", "hello\nbad")
  expect(!status.success? && invalid == "error\tunknown example\n", "multiline ID accepted")
  invalid, _, status = invoke.call("reset", "hello")
  expect(!status.success? && invalid == "error\tunknown action\n", "unknown action accepted")
  no_compiler, _, status = invoke.call("run", "hello", "")
  expect(!status.success? && no_compiler == "error\tcompiler path required\n",
         "missing compiler argument did not yield one error record")
  unreadable, _, status = Open3.capture3(binary, "source", directory, "hello", cli)
  expect(!status.success? && unreadable == "error\tunable to read source\n",
         "unreadable source did not yield one error record")

  source, _, status = invoke.call("source", "transform")
  expect(status.success? && source.include?("source\twords = [\"ruby\", \"rust\", \"native\"]\n") &&
         source.include?("source\tshouted =") &&
         source.include?("source\t#\tA string collection"), "source display failed")

  hello, _, status = invoke.call("run", "hello")
  expect(status.success? && hello.lines.count { |line| line.start_with?("started\t") } == 1 &&
         hello.include?("output\tHello from RustyRuby\n") &&
         hello.include?("result\tpassed\t0\n"), "hello run failed: #{hello.inspect}")

  transform, _, status = invoke.call("check", "transform")
  expect(status.success? && transform.include?("output\tRUBY, RUST, NATIVE\n") &&
         transform.include?("result\tpassed\t0\n"), "collection check failed: #{transform.inspect}")

  spec, _, status = invoke.call("check", "native-spec")
  expect(status.success? && spec.include?("started\tcheck\tnative-spec\n") &&
         spec.include?("output\tNative arithmetic\n") &&
         spec.include?("output\t  adds two values\n") &&
         spec.include?("result\tpassed\t0\n"), "native spec check failed: #{spec.inspect}")
  spec_run, _, status = invoke.call("run", "native-spec")
  expect(status.success? && spec_run.include?("started\trun\tnative-spec\n") &&
         spec_run.include?("output\t  adds two values\n") &&
         spec_run.include?("result\tpassed\t0\n"), "native spec Run failed: #{spec_run.inspect}")

  missing, _, status = invoke.call("run", "hello", File.join(directory, "absent-rustyrb"))
  expect(status.success? && missing.include?("output\tCannot start RustyRuby compiler:") &&
         missing.include?("result\tspawn_error\t-1\n"),
         "missing compiler was not visible: #{missing.inspect}")

  fake = File.join(directory, "fake-rustyrb")
  File.write(fake, "#!/bin/sh\nprintf 'wrong\\n'\nexit 7\n")
  FileUtils.chmod(0o755, fake)
  failed, _, status = invoke.call("check", "hello", fake)
  expect(status.success? && failed.include?("output\twrong\n") &&
         failed.include?("result\tfailed\t7\n"), "nonzero failed check lost: #{failed.inspect}")

  File.write(fake, "#!/bin/sh\nprintf 'wrong\\n'\n")
  mismatch, _, status = invoke.call("check", "hello", fake)
  expect(status.success? && mismatch.include?("result\tfailed\t0\n"),
         "zero-exit output mismatch passed: #{mismatch.inspect}")

  File.write(fake, "#!/bin/sh\nprintf 'a\\tb\\nsecond\\n'\n")
  tabbed, _, status = invoke.call("run", "hello", fake)
  expect(status.success? && tabbed.include?("output\ta\tb\n") &&
         tabbed.include?("output\tsecond\n"), "tab/multiline output changed: #{tabbed.inspect}")

  marker = File.join(directory, "launches")
  File.write(fake, "#!/bin/sh\nprintf 'x\\n' >> '#{marker}'\nprintf 'Hello from RustyRuby\\n'\n")
  invoke.call("catalog", "", fake)
  invoke.call("select", "hello", fake)
  invoke.call("source", "hello", fake)
  expect(!File.exist?(marker), "query/render actions launched an example")
  once, _, status = invoke.call("run", "hello", fake)
  expect(status.success? && once.lines.count { |line| line.start_with?("started\t") } == 1 &&
         File.readlines(marker).length == 1, "one Run event launched multiple jobs")

  File.write(fake, "#!/bin/sh\ni=0; while [ \"$i\" -lt 1000 ]; do printf '0123456789'; i=$((i+1)); done; printf '\\n'\n")
  huge, _, status = invoke.call("run", "hello", fake)
  retained = huge.lines.grep(/^output\t/).sum { |line| line.delete_prefix("output\t").chomp.length }
  expect(status.success? && retained <= 4096 && huge.include?("truncated\t4096\n"),
         "output cap failed: retained #{retained}")

  File.write(fake, "#!/bin/sh\ni=0; while [ \"$i\" -lt 5000 ]; do printf '\\n'; i=$((i+1)); done\n")
  blank, _, status = invoke.call("run", "hello", fake)
  expect(status.success? && blank.lines.grep(/^output\t/).length <= 4096 &&
         blank.include?("truncated\t4096\n"), "blank lines bypassed output cap")

  changed_core = File.join(directory, "changed_core.rb")
  File.write(changed_core, File.read(core).sub("item\\thello\\tHello\\trun", "item\\thello\\tChanged title\\trun"))
  changed_binary = File.join(directory, "changed-core")
  output, error, status = Open3.capture3(RbConfig.ruby, cli, "build", "--plugin", binding,
                                         changed_core, "--out", changed_binary)
  expect(status.success?, "changed core build failed:\n#{output}#{error}")
  changed, _, status = Open3.capture3(changed_binary, "catalog", package, "", "")
  expect(status.success? && changed.include?("item\thello\tChanged title\trun\n"),
         "Ruby core change did not change native driver output")
end

puts "Shared compiled learning core catalog, selection, source, Run/Check and error rules passed."
