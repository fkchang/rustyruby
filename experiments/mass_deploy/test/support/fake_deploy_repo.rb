require "fileutils"
require "rbconfig"

module FakeDeployRepo
  def self.prepare(repo, fixture, preload_marker)
    FileUtils.cp_r(File.join(fixture, "."), repo)
    if ENV["R2R_MASS_DEPLOY_RECORDER"]
      FileUtils.cp(ENV.fetch("R2R_MASS_DEPLOY_RECORDER"), File.join(repo, "lib/deploy_recorder.rb"))
    end
    File.chmod(0o755, File.join(repo, "bin/bundle"))
    preload = File.join(repo, "preload.rb")
    File.write(preload, "File.write(#{preload_marker.inspect}, 'used')\n")
    preload
  end

  def self.environment(repo, preload, receipt, discovery:, runner:, note:)
    {
      "PATH" => "#{repo}/bin:#{File.dirname(RbConfig.ruby)}:#{ENV.fetch('PATH')}",
      "FAKE_RECEIPT" => receipt, "FAKE_DISCOVERY_MODE" => discovery,
      "FAKE_RUNNER_MODE" => runner, "FAKE_NOTE_MODE" => note,
      "FAKE_CHILD_PID" => File.join(repo, "grandchild.pid"),
      "MASS_DEPLOY_RECORD" => nil, "MASS_DEPLOY_RECORD_PATH" => nil,
      "BUNDLE_GEMFILE" => File.join(repo, "foreign-Gemfile"),
      "RUBYOPT" => "-r#{preload}", "JIRA_TOKEN" => "fixture-present"
    }
  end
end
