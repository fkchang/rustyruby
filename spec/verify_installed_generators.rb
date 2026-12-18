require 'json'
require 'open3'
require 'rbconfig'
require 'tmpdir'
require 'fileutils'
receipt = JSON.parse(File.read(File.join(ARGV.fetch(0), 'receipt.json')))
gems = receipt.fetch('gems')
env = {'GEM_HOME' => gems, 'GEM_PATH' => gems, 'RUBYLIB' => nil, 'RUBYOPT' => nil, 'BUNDLE_GEMFILE' => nil, 'RUSTUP_TOOLCHAIN' => '1.100.1',
  'RUSTYRUBY_COMPONENT_TARGET_DIR' => File.expand_path('../target/gpui-kit-spike/target', __dir__)}
cli = File.join(gems, 'bin/rustyrb')
Dir.mktmpdir('installed-contributor-') do |directory|
  run = lambda do |*args|
    out, error, status = Open3.capture3(env, RbConfig.ruby, cli, *args, chdir: directory)
    raise "#{args.inspect}: #{out}\n#{error}" unless status.success?
    puts args.join(' ')
  end
  run.call('g', 'gpui-kit-component', 'local_input')
  run.call('component', 'check', 'components/local_input')
  File.write(File.join(directory, 'Gemfile'), "source 'https://rubygems.org'\ngem 'rustyruby-gpui', '= 0.1.0'\ngem 'rustyruby-seaorm', '= 0.1.0'\n")
  FileUtils.cp(File.join(directory, 'components/local_input/schema.rb'), File.join(directory, 'schema.rb'))
  example = File.read(File.join(directory, 'components/local_input/example.rb')).sub("from: '.'", "from: 'components/local_input'")
  File.write(File.join(directory, 'app.rb'), "require 'rustyruby/desktop'\n" + example)
  source, error, status = Open3.capture3(env, RbConfig.ruby, '-rrustyruby/commands', '-e', 'puts RustyRuby::Commands.program("app.rb").source', chdir: directory)
  raise "Installed local import failed: #{error}" unless status.success? && source.include?('mod extension_local_input')
  puts 'Normal require loads the application-local component'

  run.call('component', 'export', 'components/local_input', '--out', 'component-export')
  raise 'Missing exported native adapter' unless File.file?(File.join(directory, 'component-export/packages/rustyruby-gpui/lib/rustyruby/desktop/components/local_input/component.rs'))
  %w[activity display decorator dialog menu command_palette empty resizable].each do |kind|
    name = "local_#{kind}"
    run.call('g', 'gpui-kit-component', name, '--kind', kind)
    run.call('component', 'check', "components/#{name}")
    run.call('component', 'export', "components/#{name}", '--out', "#{kind}-export")
  end
  run.call('g', 'ruby-feature', 'integer_itself')
  run.call('feature', 'check', 'rustyrb_features/integer_itself')
  run.call('feature', 'export', 'rustyrb_features/integer_itself', '--out', 'feature-export')
  raise 'Missing exported binding' unless File.file?(File.join(directory, 'feature-export/lib/rustyruby/features/integer_itself/binding.rb'))
end
puts 'Installed standalone generators, native component test, CRuby parity and contribution exports passed.'
