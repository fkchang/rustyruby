require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module FileIdiomVerification
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze

  module_function

  def run
    Dir.mktmpdir("rustyruby files ") do |directory|
      hidden = File.join(directory, ".hidden parent")
      Dir.mkdir(hidden)
      source = <<~'RUBY'
        root = ROOT_PATH
        path = File.join(root, "vault log.txt")
        puts File.exist?(path)
        puts File.write(path, "hé\nbye\r\n")
        puts File.exist?(path)
        puts File.write(path, "new\nlast\r")
        empty = File.join(root, "empty.txt")
        puts File.write(empty, "")
        puts File.readlines(empty).length
        File.readlines(path).each { |line| puts "line=[#{line}]" }
        File.readlines(path, chomp: true).each { |line| puts "chomp=[#{line}]" }
        File.readlines(path, chomp: false).each { |line| puts "plain=[#{line}]" }
        puts File.readlines(File.join(root, "missing.txt")).length if false
        puts Dir.glob(File.join(root, "*.txt")).join("|")
        puts Dir.glob(File.join(root, "*.missing")).length
        puts Dir.glob(File.join(root, ".hidden parent", "*.rb")).join("|")
        puts Dir.glob(File.join(root, "*.?xt")).join("|")
        puts Dir.glob("*.txt").join("|")
        puts Dir.glob(".*.txt").join("|")
      RUBY
      File.write(File.join(hidden, "one.rb"), "")
      File.write(File.join(directory, ".secret.txt"), "")
      File.write(File.join(directory, "other.txt"), "")
      source = source.sub("ROOT_PATH", directory.inspect)
      path = File.join(directory, "main.rb")
      File.write(path, source)
      expected, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path, chdir: directory)
      File.delete(File.join(directory, "vault log.txt"))
      File.delete(File.join(directory, "empty.txt"))
      output, error, status = Open3.capture3(*CLI, "run", path, chdir: directory)
      raise "CRuby fixture failed: #{ruby_error}" unless ruby_status.success?
      raise "native file idioms failed: #{error}" unless status.success?
      raise "file output differs: #{expected.inspect} != #{output.inspect}" unless expected == output

      { 'File.write("x")' => "expected File.write(path, text)",
        'File.exist?(1)' => "expected a String",
        'File.readlines("x", chomp: 1)' => "chomp: true or false",
        'Dir.glob("**/*.rb")' => "literal path segments, *, and ?",
        'Dir.glob("folder/")' => "literal path segments, *, and ?" }.each do |input, diagnostic|
        File.write(path, "puts #{input}\n")
        begin
          RustyRuby::Application.new(path).compile
          raise "accepted #{input}"
        rescue RustyRuby::Unsupported => problem
          raise "wrong diagnostic: #{problem.message}" unless problem.message.include?(diagnostic) && problem.message.include?("#{path}:")
        end
      end
      File.write(path, "File.readlines(#{File.join(directory, 'missing.txt').inspect})\n")
      _, error, status = Open3.capture3(*CLI, "run", path)
      raise "missing readlines error absent" if status.success? || !error.include?("File.readlines failed")
      File.write(path, "File.write(#{File.join(directory, 'missing', 'file.txt').inspect}, 'x')\n")
      _, error, status = Open3.capture3(*CLI, "run", path)
      raise "write failure absent" if status.success? || !error.include?("File.write failed")

      compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
      compiler.commit(compiler.prepare("path = #{File.join(directory, 'repl.txt').inspect}\n"))
      raise "File completion missing" unless compiler.completion.candidates("File.rea").include?("File.readlines")
      raise "Dir completion missing" unless compiler.completion.candidates("Dir.gl") == ["Dir.glob"]
      write = compiler.prepare('bytes = File.write(path, "hé")' + "\n")
      raise "REPL byte count type missing" unless write.local_types[:bytes] == :int
      compiler.commit(write)
      lines = compiler.prepare("lines = File.readlines(path, chomp: true)\n")
      raise "REPL line type missing" unless lines.local_types[:lines] == [:shared, [:vec, :string]]
      compiler.commit(lines)
      glob = compiler.prepare("matches = Dir.glob(\"*.txt\")\n")
      raise "REPL glob type missing" unless glob.local_types[:matches] == [:shared, [:vec, :string]]
    end
    puts "CRuby file parity, diagnostics, failures, and REPL compiler passed."
  end
end

FileIdiomVerification.run
