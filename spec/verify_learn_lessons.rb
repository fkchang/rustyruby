require "base64"
require "open3"
require "rbconfig"
require "tmpdir"

root = File.expand_path("..", __dir__)
package = File.join(root, "packages/rustyruby-learn")
examples = File.join(package, "examples")
compiler = File.join(root, "bin/rustyrb")
plugin = File.join(examples, "lessons_plugin.rb")

def valid_crew_draw?(output)
  crew = %w[Basher Danny Linus Rusty]
  lines = output.lines(chomp: true)
  return false unless lines.size == 3 && lines.last.match?(/\ADoor: [1-6]\z/)

  lookouts = lines[0].delete_prefix("Lookouts: ").split(", ")
  order = lines[1].delete_prefix("Order: ").split(", ")
  lookouts.size == 2 && lookouts[0] != lookouts[1] && (lookouts - crew).empty? && order.sort == crew
end

lessons = {
  "aggregation" => ["run", "Load: 35\nHeavy enough: true\nAll keys named: true\nMissing weight entries: 0\n"],
  "optional" => ["run", "Alarm recorded: true\nAlarm sounding: false\nGuard count recorded: true\nZero is truthy: true\nCode missing: true\n"],
  "results" => ["run", "Code: 40\nRejected: entry must be positive\n"],
  "parallel" => ["run", "check west, check north, check east\n"],
  "raw-spec" => ["run-specs", "Vault code arithmetic\n  doubles the entry in Rust\n  preserves zero\n\n2 examples, 0 failures\n"],
  "interop" => ["run", "Vault number: 42\n"]
}

Dir.mktmpdir("learn-lessons-") do |directory|
  programs = File.join(root, "examples/programs")
  Dir.glob(File.join(programs, "*.rb")).sort.each do |path|
    next unless File.symlink?(path)
    fixture = File.join(examples, File.basename(path))
    raise "wrong browser source for #{path}" unless File.identical?(path, fixture)
    expected, error, status = Open3.capture3(RbConfig.ruby, path, chdir: directory)
    raise "CRuby failed on #{path}: #{error}" unless status.success?
    lessons[File.basename(path, ".rb").tr("_", "-")] = ["run", expected]
  end
  lessons.each do |id, (action, expected)|
    source = File.join(examples, "#{id.tr('-', '_')}.rb")
    snapshot = File.join(directory, "#{id.tr('-', '_')}.rb")
    File.binwrite(snapshot, File.binread(source))
    args = [RbConfig.ruby, compiler, action == "run-specs" ? "test" : "run"]
    args += %w[--format documentation] if action == "run-specs"
    args += ["--plugin", plugin] if %w[raw-spec interop].include?(id)
    output, error, status = Open3.capture3(*args, snapshot, chdir: directory)
    raise "#{id} native snapshot failed:\n#{output}#{error}" unless status.success? && error.empty?
    if id == "crew-draw"
      # The two runtimes use different generators. Check the draw, then replay
      # the native seed through the shared browser core below.
      raise "invalid draw" unless valid_crew_draw?(expected) && valid_crew_draw?(output)
      lessons[id] = [action, output]
    elsif output != expected
      raise "#{id} output differs: #{output.inspect} != #{expected.inspect}"
    end
  end

  if (core = ENV["LEARN_LESSONS_CORE"])
    workspace = File.join(directory, "workspace")
    token_dir = Dir.mktmpdir("rustyruby-learn-stop-")
    File.write(File.join(token_dir, ".owned"), "rustyruby-learn-stop-v2\n")
    token = File.join(token_dir, "stop")
    begin
      catalog, error, status = Open3.capture3(core, "catalog", package, "", compiler, workspace, "", "", token)
      raise "lesson catalog unavailable: #{catalog}#{error}" unless status.success? && error.empty?
      lessons.each do |id, (action, expected)|
        raise "#{id} missing from catalog" unless catalog.include?("item\t#{id}\t") &&
          catalog.include?("action\t#{id}\t#{action}\t")
        opened, error, status = Open3.capture3(core, "open", package, id, compiler, workspace, "", "", token)
        revision = opened[/^revision\t([0-9a-f]{64})$/, 1]
        encoded = opened[/^source64\t(.+)$/, 1]
        source = File.join(examples, "#{id.tr('-', '_')}.rb")
        raise "#{id} core open failed: #{opened}#{error}" unless status.success? && error.empty? &&
          revision && encoded && Base64.strict_decode64(encoded) == File.binread(source)
        result, error, status = Open3.capture3(core, action, package, id, compiler, workspace, revision, "", token)
        lines = result.lines.filter_map { |line| line.delete_prefix("output\t") if line.start_with?("output\t") }.join
        raise "#{id} core action failed: #{result}#{error}" unless status.success? && error.empty? &&
          result.include?("result\tpassed\t0\n") && lines == expected
      end
    ensure
      File.delete(token) if File.exist?(token)
      File.delete(File.join(token_dir, ".owned"))
      Dir.rmdir(token_dir)
    end
  end
end

puts "#{lessons.size} native lesson snapshots passed#{ENV['LEARN_LESSONS_CORE'] ? ' through the shared core' : ''}."
