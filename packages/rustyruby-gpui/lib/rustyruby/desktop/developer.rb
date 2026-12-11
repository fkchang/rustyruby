require 'rustyruby/generators'
require_relative 'compiler'

module RustyRuby::Desktop
  module Developer
    def self.generate(arguments)
      kind = 'field'
      if (index = arguments.index('--kind'))
        kind = arguments[index + 1]
        arguments.slice!(index, 2)
      end
      raise ArgumentError, '--kind must be field or activity' unless %w[field activity].include?(kind)
      name, destination = RustyRuby::Generators.destination(arguments, 'gpui-kit-component')
      builtin = File.join(__dir__, 'components', name)
      if File.directory?(builtin) && File.expand_path(destination) != File.expand_path(builtin)
        bundle = Components.new(Dir.pwd).load_bundle(builtin)
        files = bundle.manifest['files'].to_h { |file| [file, File.read(bundle.file(file), encoding: 'UTF-8')] }
        puts RustyRuby::ContributionBundle.create(destination, files)
        return
      end
      templates = File.join(__dir__, 'templates')
      example = <<~RUBY
        desktop '#{name.tr('_', ' ')} example' do
          use_component :#{name}, from: '.'
          #{"import_csv Sample, progress: :#{name}, spinner: :#{name}" if kind == 'activity'}
          editor :sample, model: Sample do
            field :name, required: true
            #{"field :value, as: :#{name}" if kind == 'field'}
          end
        end
      RUBY
      files = {
        'component.rs' => File.read(File.join(templates, "#{kind}.rs")),
        'test.rs' => File.read(File.join(templates, "#{kind}_test.rs")),
        'example.rb' => example.lines.map(&:rstrip).join("\n") + "\n",
        'schema.rb' => "class Sample\n  table :samples\n  integer :id, primary_key: true\n  string :name\n#{"  string :value\n" if kind == 'field'}end\n",
        'README.md' => <<~MD
          # #{name.tr('_', ' ')}

          This generated bundle is a working #{kind == 'field' ? 'text-input' : 'activity-label'} seed, not an inferred implementation of its name. Replace component.rs and expand test.rs for the intended control.

          From this directory:

          ```sh
          rustyrb component check .
          rustyrb component demo .
          rustyrb component export . --out /tmp/#{name}-contribution
          ```

          In an app, load the bundle explicitly with `use_component :#{name}, from: 'components/#{name}'` inside `desktop`. A packaged upstream component can be referenced by name without a local import.

          The version-1 #{kind} contract is in the SDK's component_api.rs. Field controls retain their state and subscriptions, report user changes through the supplied callback, and must not report programmatic set_value as a user edit. validate runs before persistence. Activity renderers receive progress data and must not start work during rendering.

          Add any Rust crates to the manifest dependencies map. Keep every exported file in files. Do not put credentials or application data in this bundle. Checking compiles and executes the component's native tests; use trusted source.

          Export verifies the last check's source hashes and writes an upstream directory layout, verification receipt and PR.md. Review and complete that description before opening a draft PR. Export does not push or publish.
        MD
      }
      files['component.json'] = JSON.pretty_generate(api_version: 1, kind: 'gpui-kit-component', name: name,
        component_kind: kind, **(kind == 'field' ? {schema_type: 'string'} : {}), dependencies: {},
        files: ['component.json', *files.keys]) + "\n"
      puts RustyRuby::ContributionBundle.create(destination, files)
    end

    def self.call(arguments)
      operation, path = arguments.shift(2)
      raise ArgumentError, 'Usage: rustyrb component check|demo PATH | export PATH --out DIRECTORY' unless path
      bundle = RustyRuby::ContributionBundle.new(path)
      raise ArgumentError, 'Expected a GPUI component bundle' unless bundle.kind == 'gpui-kit-component'
      if operation == 'export'
        puts bundle.export(RustyRuby::Generators.export_destination(arguments))
      elsif %w[check demo].include?(operation) && arguments.empty?
        verify(bundle, demo: operation == 'demo')
      else
        raise ArgumentError, 'Expected component check, demo or export'
      end
    end

    def self.verify(bundle, demo: false)
      Components.new(bundle.root).load_bundle(bundle.root)
      compiled = RustyRuby::Desktop.compile(bundle.file('example.rb'), schema_path: bundle.file('schema.rb'))
      target = ENV.fetch('RUSTYRUBY_COMPONENT_TARGET_DIR', File.join(Dir.home, '.cache/rustyruby/component-target'))
      Dir.mktmpdir('rustyrb-component-') do |directory|
        RustyRuby::Commands.write_cargo_project(compiled.program, directory)
        File.open(File.join(directory, 'Cargo.toml'), 'a') do |file|
          file.puts "\n[dev-dependencies.gpui-kit]\nversion = \"=0.13.0\"\nfeatures = [\"test-support\"]\n\n[profile.dev]\ndebug = 0"
        end
        lock = File.expand_path('../../../rustyruby/Cargo.lock', __dir__)
        FileUtils.cp(lock, File.join(directory, 'Cargo.lock')) if File.file?(lock)
        command = ['cargo', '+1.100.1', demo ? 'run' : 'test', '--manifest-path', File.join(directory, 'Cargo.toml'), '--target-dir', target]
        command += ['--', '--database', File.join(directory, 'demo.sqlite')] if demo
        raise ArgumentError, 'Native component verification failed' unless system(*command)
      end
      unless demo
        summary = 'Component example compiled and native tests passed with Rust 1.100.1.'
        bundle.receipt!(summary); puts summary
      end
    end
  end
end
