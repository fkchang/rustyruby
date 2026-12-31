# frozen_string_literal: true

require_relative "run"
require "digest"

module GradeBuild
  module_function

  def copy_sources(source, target)
    files = Dir.glob("**/*.rb", base: source).sort - ["check.rb"]
    hash = Digest::SHA256.new
    files.each do |name|
      path = File.join(source, name)
      raise "symlink #{name}" if File.symlink?(path)
      content = File.binread(path)
      hash << name << "\0" << content << "\0"
      dest = File.join(target,name)
      FileUtils.mkdir_p(File.dirname(dest))
      File.binwrite(dest,content)
    end
    hash
  end

  def test_copy(task, source, target)
    hash = copy_sources(source, target)
    raise "changed harness" unless FileUtils.compare_file(File.join(source,"check.rb"),File.join(__dir__,"check.rb"))
    tests = Tasks.input(task.app,false) + Tasks.input(task.app,true)
    File.write(File.join(target,"tests.json"),JSON.generate(tests))
    output, err, status = Open3.capture3({"RR_CLI"=>Tasks::CLI,"CARGO_BUILD_JOBS"=>"1"},
      RbConfig.ruby,File.join(__dir__,"check.rb"),"tests.json",chdir: target)
    warn "#{File.basename(source)}: #{err[0,400]}" unless status.success?
    {source_sha256: hash.hexdigest, pass: status.success? && output == "PASS Ruby and compiled\n"}
  end

  def grade(task, arm, root)
    dir = File.join(root,"#{task.app}-#{arm}")
    row = JSON.parse(File.read(dir+".json"),symbolize_names: true)
    raise "missing usage: #{dir}" unless row[:input_tokens] && row[:output_tokens]
    result = Dir.mktmpdir("rr-replay") { |d| test_copy(task,dir,d) }
    row.merge(result)
  end
end

if $PROGRAM_NAME == __FILE__
  root = File.expand_path(ARGV.fetch(0))
  Tasks::ALL.each do |task|
    BuildStudy::ARMS.each do |arm|
      puts JSON.generate(GradeBuild.grade(task,arm,root))
    end
  end
end
