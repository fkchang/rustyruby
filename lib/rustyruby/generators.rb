require 'optparse'
require 'open3'
require 'rbconfig'
require_relative 'contribution_bundle'

module RustyRuby
  module Generators
    def self.call(arguments)
      kind = arguments.shift
      if kind == 'gpui-kit-component'
        load_desktop!
        return Desktop::Developer.generate(arguments)
      end
      raise ArgumentError, 'Usage: rustyrb g ruby-feature NAME [--directory PATH] [--local]' unless kind == 'ruby-feature'
      name, destination = destination(arguments, kind)
      files = {
        'binding.rb' => "expression(:itself, receiver: :int, returns: :int) { |receiver| \"(\#{receiver})\" }\n",
        'example.rb' => "puts (-7).itself\nputs 0.itself\nputs 42.itself\n",
        'verify.rb' => "require 'rustyruby/generators'\nRustyRuby::Generators.check_feature(__dir__)\n",
        'README.md' => <<~MD
          # #{name.tr('_', ' ')}

          The starter implements `Integer#itself`. Replace `binding.rb` and
          `example.rb` with your method and examples. Document the receiver,
          return type, limits and expected failures here. Add new files to
          `component.json`. For the agent guide, run `rustyrb skills` and
          open `rustyruby-feature`.

          From this directory run

          ```sh
          rustyrb run --plugin ./binding.rb example.rb
          rustyrb feature check .
          rustyrb makepr .
          ```

          The check compares stdout and requires successful exits under CRuby
          and the native compiler. Test failure cases separately. Grammar and
          type-system changes require compiler work.

          Review the file list before adding `--publish --summary "Describe the change"`
          to `makepr` for a draft PR. For a local export instead, run
          `rustyrb feature export . --out /tmp/#{name}-contribution`.
        MD
      }
      manifest = {api_version: 1, kind: kind, name: name, files: ['component.json', *files.keys]}
      files['component.json'] = JSON.pretty_generate(manifest) + "\n"
      puts ContributionBundle.create(destination, files)
    end

    def self.destination(arguments, kind)
      directory = nil; local = false
      OptionParser.new do |options|
        options.on('--directory PATH') { |path| directory = File.expand_path(path) }
        options.on('--local') { local = true }
      end.parse!(arguments)
      raise ArgumentError, 'Expected one lowercase component/feature name' unless arguments.one?
      name = arguments.first.tr('-', '_')
      raise ArgumentError, 'Name must be a lowercase identifier' unless name.match?(/\A[a-z][a-z0-9_]*\z/)
      repository = File.file?('rustyruby.gemspec') && File.directory?('packages/rustyruby-gpui')
      base = if directory then directory
        elsif repository && !local
          kind == 'gpui-kit-component' ? 'packages/rustyruby-gpui/lib/rustyruby/desktop/components' : 'lib/rustyruby/features'
        else
          kind == 'gpui-kit-component' ? 'components' : 'rustyrb_features'
        end
      [name, File.expand_path(File.join(base, name))]
    end

    def self.feature(arguments)
      operation, path = arguments.shift(2)
      raise ArgumentError, 'Usage: rustyrb feature check PATH | export PATH --out DIRECTORY' unless path
      return check_feature(path) if operation == 'check' && arguments.empty?
      if operation == 'export'
        output = export_destination(arguments)
        bundle = ContributionBundle.new(path)
        raise ArgumentError, 'Expected a ruby-feature bundle' unless bundle.kind == 'ruby-feature'
        return puts bundle.export(output)
      end
      raise ArgumentError, 'Expected feature check or export'
    end

    def self.check_feature(path)
      require_relative 'commands'
      bundle = ContributionBundle.new(path)
      raise ArgumentError, 'Expected a ruby-feature bundle' unless bundle.kind == 'ruby-feature'
      ruby_output, ruby_error, status = Open3.capture3(RbConfig.ruby, bundle.file('example.rb'))
      raise ArgumentError, "Ruby oracle failed: #{ruby_error}" unless status.success?
      compiled = Commands.program(bundle.file('example.rb'), plugins: [bundle.file('binding.rb')])
      Dir.mktmpdir('rustyrb-feature-') do |directory|
        binary = File.join(directory, 'example')
        Commands.compile_native(compiled, bundle.file('example.rb'), binary)
        native_output, native_error, result = Open3.capture3(binary)
        raise ArgumentError, "Native behavior differs from CRuby.\nRuby: #{ruby_output.inspect}\nNative: #{native_output.inspect}\n#{native_error}" unless result.success? && native_output == ruby_output
      end
      summary = 'CRuby and compiled-native example stdout match; both exited successfully.'
      bundle.receipt!(summary); puts summary
    end

    def self.export_destination(arguments)
      output = nil
      OptionParser.new { |options| options.on('--out PATH') { |path| output = path } }.parse!(arguments)
      raise ArgumentError, 'export requires --out DIRECTORY and no extra arguments' unless output && arguments.empty?
      output
    end

    def self.component(arguments)
      load_desktop!
      Desktop::Developer.call(arguments)
    end

    def self.load_desktop!
      local = File.expand_path('../..', __dir__)
      source = File.join(local, 'packages/rustyruby-gpui/lib')
      if File.file?(File.join(source, 'rustyruby/desktop/developer.rb'))
        $LOAD_PATH.unshift(File.join(local, 'lib'), File.join(local, 'packages/rustyruby-seaorm/lib'), source)
      end
      require 'rustyruby/desktop/developer'
    rescue LoadError => error
      raise LoadError, "GPUI component commands require rustyruby-gpui: #{error.message}"
    end
  end
end
