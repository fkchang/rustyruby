require "open3"
require "tmpdir"
require "fileutils"
require_relative "fixtures/project_switching"
require_relative "fixtures/collection_search"
require_relative "fixtures/threshold_search"

Dir.chdir(File.expand_path("..", __dir__))
fixture = "spec/fixtures/project_switching.rb"
cli = [RbConfig.ruby, "bin/rustyrb", "--param=i64"]
def run(*args)
  out, err, status = Open3.capture3(*args)
  abort "#{args.first} failed: #{err}\n#{out}" unless status.success?
  out
end

Dir.mktmpdir do |dir|
  crate = File.join(dir, "caller")
  FileUtils.cp_r("spec/caller", crate)
  source = File.join(crate, "src/lib.rs")
  generated = run(*cli, fixture)
  abort "output differs from snapshot" unless generated == File.read(source)
  File.write(source, generated)
  Dir.chdir(crate) do
    run("cargo", "test", "--offline")
    counts = [-(2**63), *(-1..12), 2**63 - 1]
    native = run("cargo", "run", "--offline", "--quiet", "--", *counts.map(&:to_s)).lines.map(&:chomp)
    abort "CRuby and Rust disagree" unless native == counts.map { |n| ProjectSwitching.classify(n) }
    puts "Cargo tests passed; CRuby and native Rust agreed on all #{counts.size} inputs."
  end
  changed = File.join(dir, "changed.rb")
  File.write(changed, File.read(fixture).sub("0..3", "0..2").sub("'low'", "'quiet'"))
  updated = run(*cli, changed)
  abort "source edit did not propagate" unless updated.include?('0..=2 => "quiet"')
  File.write(changed, File.read(fixture).sub("'low'", "send(:low)"))
  out, err, status = Open3.capture3(*cli, changed)
  abort "missing source diagnostic" unless !status.success? && out.empty? && err.include?("#{changed}:4:")
  puts "Source edit propagated; dynamic send rejected on Ruby line 4."
end

search_fixture = "spec/fixtures/collection_search.rb"
search_cli = [RbConfig.ruby, "bin/rustyrb", "--param=[i64]"]
inputs = [[], [-3, 0], [1], [-1, 0, 4], [2, 9, 1], [-(2**63), 2**63 - 1]]

Dir.mktmpdir do |dir|
  crate = File.join(dir, "caller")
  FileUtils.cp_r("spec/caller", crate)
  source = File.join(crate, "src/lib.rs")
  generated = run(*search_cli, search_fixture)
  File.open(source, "a") { |file| file.puts generated }

  assertions = inputs.map do |values|
    result = CollectionSearch.first_positive(values.freeze)
    expected = result.nil? ? "None" : "Some(#{result})"
    "    assert_eq!(first_positive(&#{values.inspect}), #{expected});"
  end
  File.write(File.join(crate, "tests/search.rs"), <<~RUST)
    use project_switching::first_positive;
    #[test]
    fn matches_cruby() {
    #{assertions.join("\n")}
    }
  RUST

  changed = File.join(dir, "changed.rb")
  original = File.read(search_fixture)
  File.write(changed, original.sub("value > 0", "value <= -2"))
  updated = run(*search_cli, changed)
  abort "search edit did not propagate" unless updated.include?("value <= -2")
  File.write(changed, original.sub("value > 0", "value.send(:positive?)"))
  out, err, status = Open3.capture3(*search_cli, changed)
  abort "missing search diagnostic" unless !status.success? && out.empty? && err.include?("#{changed}:3:")

  Dir.chdir(crate) { run("cargo", "test", "--offline") }
  puts "Collection search matched CRuby on all #{inputs.size} inputs, including empty, miss, and first of multiple hits."
  puts "Search predicate edit propagated; unsupported predicate rejected on Ruby line 3."
end

Dir.mktmpdir do |dir|
  cli = [RbConfig.ruby, "bin/rustyrb", "--param=[i64]", "--param=i64"]
  fixture = "spec/fixtures/threshold_search.rb"
  crate = File.join(dir, "rules")
  run(*cli, "--out", crate, fixture)
  manifest = File.join(crate, "Cargo.toml")
  source = File.join(crate, "src/lib.rs")
  abort "crate and stdout differ" unless File.read(source) == run(*cli, fixture)
  run("cargo", "test", "--offline", "--manifest-path", manifest)

  # A second package exercises the exported function as a downstream dependency.
  consumer = File.join(dir, "consumer")
  FileUtils.mkdir_p(File.join(consumer, "src"))
  File.write(File.join(consumer, "Cargo.toml"), <<~TOML)
    [package]
    name = "native_consumer"
    version = "0.1.0"
    edition = "2021"

    [dependencies]
    rustyruby_rules = { path = "../rules" }
  TOML
  cases = [
    [[], 0], [[-3, 1], 2], [[3, 5, 4], 3], [[3, 5, 4], 4],
    [[4, 4], 4], [[-9, -3, -2], -4], [[-(2**63)], -(2**63)],
    [[0, 2**63 - 1], 2**63 - 1]
  ]
  assertions = cases.map do |values, minimum|
    found = ThresholdSearch.first_at_least(values.freeze, minimum)
    expected = found.nil? ? "None" : "Some(#{found})"
    "    assert_eq!(first_at_least(&#{values.inspect}, #{minimum}), #{expected});"
  end
  File.write(File.join(consumer, "src/main.rs"), <<~RUST)
    use rustyruby_rules::first_at_least;
    fn main() {
    #{assertions.join("\n")}
    }
  RUST
  Dir.chdir(consumer) { run("cargo", "run", "--quiet", "--offline") }

  out, err, status = Open3.capture3(RbConfig.ruby, "bin/rustyrb", "--param=[i64]", fixture)
  unless !status.success? && out.empty? && err.include?("#{fixture}:2:")
    abort "missing diagnostic for parameter count mismatch"
  end

  original = File.read(source)
  _, _, status = Open3.capture3(*cli, "--out", crate, fixture)
  abort "existing destination overwritten" unless !status.success? && File.read(source) == original

  invalid = File.join(dir, "invalid.rb")
  File.write(invalid, File.read(fixture).sub("value >= minimum", "value.send(:positive?)"))
  dest = File.join(dir, "invalid-crate")
  out, err, status = Open3.capture3(*cli, "--out", dest, invalid)
  unless !status.success? && out.empty? && err.include?("#{invalid}:3:") && !File.exist?(dest)
    abort "invalid source did not fail cleanly: #{err}"
  end
  puts "Standalone crate passed Cargo tests offline; independent Rust consumer matched CRuby on #{cases.size} threshold searches."
end
require_relative "verify_programs"
require_relative "verify_iteration"
require_relative "verify_character_iteration"
require_relative "verify_indexed_characters"
require_relative "verify_local_ownership"
require_relative "verify_enumerators"
require_relative "verify_pipelines"
require_relative "verify_aggregation"
require_relative "verify_array_idioms"
require_relative "verify_array_accumulators"
require_relative "verify_range_enumerable"
require_relative "verify_symbol_blocks"
require_relative "verify_control_idioms"
require_relative "verify_method_arguments"
require_relative "verify_contracts"
require_relative "verify_method_map"
require_relative "verify_cli_output"
require_relative "verify_check"
require_relative "verify_compiler_service"
require_relative "verify_mcp_repair"
require_relative "verify_catalog"
require_relative "verify_agent_context"
require_relative "verify_agent_tools"
require_relative "verify_test_cache"
require_relative "verify_matcher_parity"
require_relative "verify_struct_records"
require_relative "verify_string_operations"
require_relative "verify_split"
require_relative "verify_string_idioms"
require_relative "verify_regex"
require_relative "verify_scalar_conversions"
require_relative "verify_array_cleanup"
require_relative "verify_array_mutations"
require_relative "verify_preview_map"
require_relative "verify_array_shapes"
require_relative "verify_hash_iteration_join"
require_relative "verify_stdio_idioms"
require_relative "verify_parallel_output"
require_relative "verify_parallel_io"
require_relative "verify_parallel_captures"
require_relative "verify_file_idioms"
require_relative "verify_numeric_idioms"
require_relative "verify_calendar"
require_relative "verify_random_idioms"
require_relative "verify_sets"
require_relative "verify_json_env"
require_relative "verify_optional_fallbacks"
require_relative "verify_short_circuit"
require_relative "verify_destructuring"
require_relative "verify_patterns"
require_relative "verify_repl_patterns"
require_relative "verify_block_chains"
require_relative "verify_yield"
require_relative "verify_repl_blocks"
require_relative "verify_mutable_objects"
require_relative "verify_safe_navigation"
require_relative "verify_hash_dig"
require_relative "verify_hash_operations"
require_relative "verify_hash_mutations"
require_relative "verify_phlex"
require_relative "verify_score_report"
require_relative "verify_conversions"
require_relative "verify_native_import"
require_relative "verify_renamed_desktop_paths"
require_relative "verify_ratatui"
require_relative "verify_ratatui_tutorials"
RatatuiTutorialChecks.verify
require_relative "verify_ratcn"
RatcnChecks.verify
require_relative "verify_tutorial_core"
require_relative "verify_warp"
require_relative "verify_loco"
LocoChecks.syntax_checks
require_relative "verify_mass_deploy"
MassDeployChecks.verify
require_relative "verify_deploy_workflow"
DeployWorkflowChecks.verify
abort "developer UX specs failed" unless system(RbConfig.ruby, "-rrspec/core", "-e",
  "exit RSpec::Core::Runner.run(ARGV)", File.join(__dir__, "developer_ux_spec.rb"))
require_relative "../koans/verify"
Koans.verify
