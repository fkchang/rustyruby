require 'rustyruby/generators'
require_relative 'compiler'

module RustyRuby::Desktop
  module Developer
    SCAFFOLDS = {
      'field' => 'text input', 'activity' => 'activity label', 'display' => 'title and text renderer',
      'decorator' => 'field help trigger', 'dialog' => 'confirmation dialog',
      'menu' => 'dropdown and context menu', 'command_palette' => 'searchable command palette',
      'empty' => 'empty state with an optional action', 'resizable' => 'two retained resizable panels',
      'virtual_list' => 'virtual record browser', 'icon' => 'bundled file and folder icons',
      'record_details' => 'read-only saved record details'
    }.freeze

    def self.generate(arguments)
      kind = 'field'
      if (index = arguments.index('--kind'))
        kind = arguments[index + 1]
        arguments.slice!(index, 2)
      end
      raise ArgumentError, "--kind must be one of #{Components::KINDS.join(', ')}" unless SCAFFOLDS.key?(kind)
      name, destination = RustyRuby::Generators.destination(arguments, 'gpui-kit-component')
      builtin = File.join(__dir__, 'components', name)
      if File.directory?(builtin) && File.expand_path(destination) != File.expand_path(builtin)
        bundle = Components.new(Dir.pwd).load_bundle(builtin)
        files = bundle.manifest['files'].to_h { |file| [file, File.read(bundle.file(file), encoding: 'UTF-8')] }
        puts RustyRuby::ContributionBundle.create(destination, files)
        return
      end
      templates = File.join(__dir__, 'templates')
      files = {
        'component.rs' => File.read(File.join(templates, "#{kind}.rs")),
        'test.rs' => File.read(File.join(templates, "#{kind}_test.rs")),
        'example.rb' => example(name, kind),
        'schema.rb' => "class Sample\n  table :samples\n  integer :id, primary_key: true\n  string :name\n#{"  string :value\n" if kind == 'field'}end\n",
        'README.md' => <<~MD
          # #{name.tr('_', ' ')}

          This bundle starts with a working #{SCAFFOLDS.fetch(kind)}. Update component.rs and test.rs for the intended behavior.

          Update the example, schema and README to describe the control.
          List all files in `component.json`. Run `rustyrb skills` for the
          `rustyruby-gpui-component` agent guide. Checks and demos need
          GPUI, SeaORM and Rust 1.100.1 on macOS.

          From this directory run

          ```sh
          rustyrb component check .
          rustyrb component demo .
          rustyrb makepr .
          ```

          Review the file list before adding `--publish --summary "Describe the change"`
          to `makepr` for a draft PR. For a local export instead, run
          `rustyrb component export . --out /tmp/#{name}-contribution`.

          In an app, load the bundle explicitly with `use_component :#{name}, from: 'components/#{name}'` inside `desktop`. A packaged upstream component can be referenced by name without a local import.

          The version-1 #{kind} contract is in the SDK's component_api.rs and the component contribution guide.

          Add any Rust crates to the manifest dependencies map. Keep every exported file in files. Do not put credentials or application data in this bundle. Checking compiles and executes the component's native tests; use trusted source.

          Export verifies the last check's source hashes and writes an upstream directory layout, verification receipt and PR.md. Review and complete that description before opening a draft PR. Export does not push or publish.
        MD
      }
      files['component.json'] = JSON.pretty_generate(api_version: 1, kind: 'gpui-kit-component', name: name,
        component_kind: kind, **(kind == 'field' ? {schema_type: 'string'} : {}),
        **(kind == 'icon' ? {icons: %w[file_code folder_open]} : {}), dependencies: {},
        files: ['component.json', *files.keys]) + "\n"
      puts RustyRuby::ContributionBundle.create(destination, files)
    end

    def self.example(name, kind)
      declaration = case kind
      when 'activity' then "import_csv Sample, progress: :#{name}, spinner: :#{name}"
      when 'display' then "feedback :#{name}"
      when 'dialog' then "import_csv Sample, review_dialog: true, dialog: :#{name}"
      when 'menu' then "menu 'Samples', actions: [:new_sample, :save], component: :#{name}"
      when 'command_palette' then "command_palette shortcut: 'primary-k', component: :#{name}"
      when 'resizable' then "resizable_panels :records, :editor, component: :#{name}"
      end
      field = 'field :name, required: true'
      field += ", tooltip: 'Helpful text', tooltip_component: :#{name}" if kind == 'decorator'
      lines = ["desktop '#{name.tr('_', ' ')} example' do", "  use_component :#{name}, from: '.'"]
      if %w[menu command_palette].include?(kind)
        lines.concat ['', "  action :new_sample, label: 'New sample' do", '    new_record :sample', '  end', '']
      end
      lines << "  #{declaration}" if declaration
      details = kind == 'record_details' ? ", details: :#{name}" : ''
      lines.concat ['', "  editor :sample, model: Sample#{details} do", "    #{field}"]
      lines << "    field :value, as: :#{name}" if kind == 'field'
      if kind == 'menu'
        lines << '    table :name'
        lines << "    context_menu actions: [:open_selected], component: :#{name}"
      end
      if kind == 'empty'
        lines << '    table :name'
        lines << "    empty_state :no_records, title: 'No samples yet', description: 'Create a sample to see it here.', action: :new_record, component: :#{name}"
      end
      lines << "    virtual_list :name, component: :#{name}" if kind == 'virtual_list'
      lines << "    empty_state :no_records, icon: :folder_open, icon_component: :#{name}" if kind == 'icon'
      lines.concat ['  end', 'end']
      lines.join("\n") + "\n"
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
      Dir.mktmpdir('rustyrb-component-') do |directory|
        target = ENV.fetch('RUSTYRUBY_COMPONENT_TARGET_DIR', File.join(directory, 'target'))
        RustyRuby::Commands.write_cargo_project(compiled.program, directory)
        File.open(File.join(directory, 'Cargo.toml'), 'a') do |file|
          file.puts "\n[dev-dependencies.gpui-kit]\nversion = \"=0.13.0\"\nfeatures = [\"test-support\"]\n\n[profile.dev]\ndebug = 0"
        end
        lock = File.expand_path('../../../rustyruby/Cargo.lock', __dir__)
        FileUtils.cp(lock, File.join(directory, 'Cargo.lock')) if File.file?(lock)
        command = ['cargo', '+1.100.1', demo ? 'build' : 'test', '--manifest-path', File.join(directory, 'Cargo.toml'), '--target-dir', target]
        framework = 'gpui' unless ENV.key?('RUSTYRUBY_COMPONENT_TARGET_DIR')
        success = RustyRuby::BuildCache.with(framework, directory, {}) { |env| system(env, *command) }
        if demo && success
          binary = File.join(target, 'debug', "rustyruby_program#{RbConfig::CONFIG['EXEEXT']}")
          success = system([binary, binary], '--database', File.join(directory, 'demo.sqlite'))
        end
        raise ArgumentError, 'Native component verification failed' unless success
      end
      unless demo
        summary = 'Component example compiled and native tests passed with Rust 1.100.1.'
        bundle.receipt!(summary); puts summary
      end
    end
  end
end
