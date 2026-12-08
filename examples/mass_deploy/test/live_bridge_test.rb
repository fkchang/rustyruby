require "minitest/autorun"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

class LiveBridgeTest < Minitest::Test
  BRIDGE = File.expand_path("../live_bridge.rb", __dir__)

  def test_discovery_emits_canonical_classification_without_raw_debug
    fake_repo do |repo|
      output, errors, status = Open3.capture3({"FAKE_DISCOVERY_MODE" => "normal"},
        RbConfig.ruby, BRIDGE, "discover", repo)
      assert status.success?, errors
      envelope = JSON.parse(output)
      assert_equal "discovery", envelope.fetch("type")
      assert_equal ["from-canonical-policy"], envelope.fetch("systems")
      assert_equal "Elsewhere from policy", envelope.fetch("elsewhere_note")
      refute_includes output, "raw Jira debug"
    end
  end

  def test_failed_discovery_does_not_publish_title_like_output
    fake_repo do |repo|
      output, errors, status = Open3.capture3({"FAKE_DISCOVERY_MODE" => "failed"},
        RbConfig.ruby, BRIDGE, "discover", repo)
      refute status.success?
      assert_empty output
      assert_includes errors, "Candidate discovery failed"
      refute_includes errors, "raw Jira debug"
    end
  end

  def test_discovery_distinguishes_empty_and_malformed_titles
    with_fixture_repo do |repo, receipt|
      empty, errors, status = Open3.capture3({"FAKE_RECEIPT" => receipt,
        "FAKE_DISCOVERY_MODE" => "empty"}, RbConfig.ruby, BRIDGE, "discover", repo)
      assert status.success?, errors
      assert_empty JSON.parse(empty).fetch("systems")

      %w[malformed silent].each do |mode|
        output, error, failed = Open3.capture3({"FAKE_RECEIPT" => receipt,
          "FAKE_DISCOVERY_MODE" => mode}, RbConfig.ruby, BRIDGE, "discover", repo)
        refute failed.success?
        assert_empty output
        assert_includes error, "no valid deploy title"
        refute_includes error, "raw Jira debug"
      end
    end
  end

  def test_run_execs_one_whole_list_with_original_bundle_context
    with_fixture_repo do |repo, receipt|
      environment = {"FAKE_RECEIPT" => receipt, "FAKE_RUNNER_MODE" => "success",
        "BUNDLE_GEMFILE" => "/tmp/foreign-consumer-Gemfile",
        "PATH" => "#{repo}/bin:#{File.dirname(RbConfig.ruby)}:#{ENV.fetch('PATH')}"}
      output, errors, status = Open3.capture3(environment, RbConfig.ruby, BRIDGE,
        "run", repo, "true", "Elsewhere: labs", "admin", "billing-engine")
      assert status.success?, errors
      assert_includes output, "admin deployed"
      receipts = File.readlines(receipt).map { |line| JSON.parse(line) }
      bundle = receipts.select { |row| row.fetch("kind") == "bundle" }
      runner = receipts.select { |row| row.fetch("kind") == "runner" }
      assert_equal 1, bundle.length
      assert_equal 1, runner.length
      assert_equal ["--systems", "admin,billing-engine", "--cms-skipped", "--also-say", "Elsewhere: labs"],
        runner.first.fetch("argv")
      assert_equal File.realpath(repo), runner.first.fetch("cwd")
      assert_equal File.join(repo, "Gemfile"), runner.first.fetch("bundle_gemfile")
      assert_equal false, runner.first.fetch("rubyopt_present")
    end
  end

  def test_relative_repo_path_is_resolved_before_child_chdir
    with_fixture_repo do |repo, receipt|
      relative = File.basename(repo)
      output, errors, status = Open3.capture3({"FAKE_RECEIPT" => receipt},
        RbConfig.ruby, BRIDGE, "discover", relative, chdir: File.dirname(repo))
      assert status.success?, errors
      assert_equal ["admin", "billing-engine"], JSON.parse(output).fetch("systems")
    end
  end

  private

  def fake_repo
    Dir.mktmpdir("mass-deploy-bridge-") do |repo|
      FileUtils.mkdir_p(File.join(repo, "bin"))
      FileUtils.mkdir_p(File.join(repo, "lib"))
      File.write(File.join(repo, "bin/deploy_string"), <<~RUBY)
        mode = ENV.fetch("FAKE_DISCOVERY_MODE")
        puts "raw Jira debug"
        puts "12/8/2026 billing engine, admin, labs deploy"
        exit 7 if mode == "failed"
      RUBY
      File.write(File.join(repo, "lib/system_list.rb"), <<~RUBY)
        module SystemList
          Result = Struct.new(:deploy) do
            def elsewhere_note = "Elsewhere from policy"
            def unrecognized_note = nil
            def spoken_note = nil
          end
          def self.classify(title)
            raise "wrong title" unless title.include?("billing engine")
            Result.new(["from-canonical-policy"])
          end
          def self.cms_skipped?(title) = title.include?("cms")
        end
      RUBY
      yield repo
    end
  end

  def with_fixture_repo
    Dir.mktmpdir("mass-deploy-original-") do |repo|
      fixture = File.expand_path("fixtures/live_repo", __dir__)
      FileUtils.cp_r(File.join(fixture, "."), repo)
      File.chmod(0o755, File.join(repo, "bin/bundle"))
      receipt = File.join(repo, "receipt.jsonl")
      yield repo, receipt
    end
  end
end
