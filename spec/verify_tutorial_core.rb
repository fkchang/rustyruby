require "open3"
require "rbconfig"
require "tmpdir"

root = File.expand_path("..", __dir__)
cli = [RbConfig.ruby, File.join(root, "bin/ruby2rust")]

Dir.mktmpdir("ruby2rust-tutorial-core-") do |directory|
  loop_source = File.join(directory, "loops.rb")
  File.write(loop_source, <<~RUBY)
    finished = false
    count = 0
    until finished
      count = count + 1
      finished = count >= 3
    end
    finished = false
    while (!finished || count == 3) && count < 5
      count = count + 1
      finished = count >= 5
    end
    puts count
  RUBY
  stdout, stderr, status = Open3.capture3(*cli, "run", loop_source)
  abort "loop lowering failed: #{stderr}" unless status.success? && stdout == "5\n"

  File.write(loop_source, "begin; puts 1; end while false\n")
  _, error, status = Open3.capture3(*cli, "emit", loop_source)
  abort "post-test loop lost first iteration" unless !status.success? && error.include?("#{loop_source}:1:")

  base = File.join(directory, "base.rb")
  File.write(base, <<~RUBY)
    native_surface 'ratatui::UI', version: '=0.29.0' do
      dependency 'itoa', version: '=1.0.17'
      operation :run, on: :class, args: [], yields: :terminal do |_receiver, _args, terminal, body|
        "{ let #{'#{terminal}'} = (); #{'#{body}'} }"
      end
    end
  RUBY
  extension = File.join(directory, "extension.rb")
  File.write(extension, <<~RUBY)
    use_plugin #{base.inspect}
    extend_surface 'ratatui::UI' do
      dependency 'serde_json', version: '=1.0.151'
      operation :ready, on: :terminal, args: [], returns: :bool do |_terminal, _args|
        'true'
      end
    end
    rewrite_statement(:run!, receiver_call: :screen) do |call, emit|
      emit.call(call, 'finished = true')
      true
    end
  RUBY
  program = File.join(directory, "screen.rb")
  File.write(program, <<~RUBY)
    rust_import 'ratatui::UI', as: :UI
    finished = false
    UI.run do |terminal|
      until finished
        finished = terminal.ready
      end
    end
  RUBY
  source, error, status = Open3.capture3(*cli, "emit", "--plugin", extension, program)
  abort "surface extension failed: #{error}" unless status.success? &&
    source.include?("while !(v_finished)") && source.include?("v_finished = true;") &&
    !source.include?("let mut v_finished = true;")

  require File.join(root, "lib/ruby2rust/program")
  registry = Ruby2Rust::Conversions.new
  registry.load(extension)
  result = Ruby2Rust::Program.new(program, conversions: registry).compile
  abort "surface dependency was not imported" unless result.dependencies ==
    {"ratatui" => "=0.29.0", "itoa" => "=1.0.17", "serde_json" => "=1.0.151"}

  conflicting = File.join(directory, "conflicting.rb")
  File.write(conflicting, <<~RUBY)
    native_surface 'other::UI', version: '=1.0.0' do
      dependency 'serde_json', version: '=1.0.150'
    end
  RUBY
  File.write(program, "rust_import 'ratatui::UI', as: :UI\nrust_import 'other::UI', as: :OtherUI\n")
  _source, error, status = Open3.capture3(*cli, "emit", "--plugin", extension,
    "--plugin", conflicting, program)
  abort "missing located version conflict: #{error}" unless !status.success? &&
    error.include?("#{program}:2: conflicting versions for crate serde_json")

  File.write(program, "finished = false\nscreen.run!\nputs finished\n")
  source, error, status = Open3.capture3(*cli, "emit", "--plugin", extension, program)
  abort "rewrite lost outer local mutation: #{error}" unless status.success? &&
    source.include?("v_finished = true;") && !source.include?("let mut v_finished = true;")

  begin
    registry.extend_surface('ratatui::UI') do
      operation :ready, on: :terminal, args: [], returns: :bool do |_terminal, _args|
        'false'
      end
    end
    abort "duplicate surface operation was accepted"
  rescue ArgumentError => error
    abort "unexpected duplicate diagnostic: #{error.message}" unless error.message.include?("ambiguous surface operation ready")
  end
end

puts "Loop lowering, outer-local mutation, and native surface extension passed."
