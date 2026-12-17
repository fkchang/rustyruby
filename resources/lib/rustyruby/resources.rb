require "fileutils"
require "optparse"
require_relative "../../../examples/crew_roster/resource_base"
require_relative "../../../examples/gpui_roster/gpui_generator"
require_relative "../../../examples/gpui_roster/ratcn_generator"
require_relative "../../../packages/rustyruby-topcoat/script/roster_contract"

module RustyRuby
  Resource = CrewRoster::Resource

  module Resources
    ROOT = File.expand_path("../../..", __dir__)
    STARTERS = {"crew" => "crew_roster", "projects" => "project_manager"}.freeze
    STORE = "gems/crew_roster_store"
    TARGETS = %w[tui desktop web].freeze
    USAGE = <<~HELP
      Usage: rustyrb-resource new DIRECTORY [--example crew|projects]
             rustyrb-resource generate [resource.rb] [--ui tui|desktop|web|all] [--out NEW_DIRECTORY]
      Edit the Ruby declaration, then generate a fresh directory for all three apps.
      Only load resource files you trust. The generator runs Ruby code.
    HELP
    module_function

    def run(argv)
      case argv.shift
      when "new"
        path = argv.shift
        example = argv.empty? ? "crew" : (argv.shift == "--example" && argv.shift)
        raise ArgumentError, USAGE unless path && STARTERS.key?(example) && argv.empty?
        create(File.expand_path(path), example)
      when "generate"
        out = "generated"
        ui = "all"
        OptionParser.new do |parser|
          parser.on("--out DIR") { |dir| out = dir }
          parser.on("--ui TARGET", TARGETS + ["all"]) { |target| ui = target }
        end.parse!(argv)
        raise ArgumentError, USAGE if argv.size > 1
        generate(File.expand_path(argv.first || "resource.rb"), File.expand_path(out), ui)
      when "--help", "-h", nil
        puts USAGE
      else
        raise ArgumentError, USAGE
      end
    end

    def create(path, example)
      source = File.read(File.join(ROOT, "examples", STARTERS.fetch(example), "resource.rb"))
      # Supply an ordinary, editable application with only the resource declaration.
      source = source.lines.drop_while { |line| !line.start_with?("  RESOURCE = ") }
      raise ArgumentError, "missing starter declaration" if source.empty?
      source = source[0...-1].map { |line| line.delete_prefix("  ") }.join
      source.sub!(/\ARESOURCE = (CrewRoster::)?Resource.new/, "RustyRuby::Resource.new")
      Dir.mkdir(path)
      File.write(File.join(path, "resource.rb"), "require \"rustyruby/resources\"\n\n#{source}")
      puts "Created #{path}/resource.rb. Run rustyrb-resource generate from that directory."
    end

    def generate(path, output, ui = "all")
      raise ArgumentError, "output already exists: #{output}" if File.exist?(output) || File.symlink?(output)
      declaration = Module.new.module_eval(File.read(path), path, 1)
      raise ArgumentError, "expected a RustyRuby::Resource declaration" unless declaration.is_a?(Resource)
      files = render(declaration, ui)
      Dir.mkdir(output)
      files.each do |name, body|
        file = File.join(output, name)
        FileUtils.mkdir_p(File.dirname(file))
        File.binwrite(file, body)
      end
      puts "Generated #{files.length} files in #{output} (#{ui})."
    end

    def render(resource, ui = "all")
      version = Gem.loaded_specs["rustyruby-resources"]&.version&.to_s || "0.1.0"
      targets = ui == "all" ? TARGETS : [ui]
      targets.each_with_object({}) do |target, result|
        files = case target
        when "desktop" then desktop_files(resource, version)
        when "tui" then tui_files(resource, version)
        when "web" then RosterContract.files(resource)
        else raise ArgumentError, USAGE
        end
        files.each { |name, content| result[File.join(target, name)] = content }
      end
    end

    def desktop_files(resource, version)
      CrewRosterGPUI.files(resource).merge(
        "schema.rb" => resource.schema_rb, "sample_crew.csv" => resource.csv,
        "rust-toolchain.toml" => File.read(File.join(ROOT, "examples/gpui_roster/rust-toolchain.toml")),
        "Gemfile" => gemfile("gpui", version) + "gem 'rustyruby-seaorm', '= #{version}'\n")
    end

    def tui_files(resource, version)
      tui = CrewRosterRatcn.render(resource)
      tui["Gemfile"] = gemfile("ratcn", version) + "gem 'crew_roster_store', path: '#{STORE}'\n"
      %w[crew_roster_store.gemspec rustyruby/features.json rustyruby/roster.rb rustyruby/roster.rs].each do |name|
        body = File.binread(File.join(ROOT, "examples/ratcn_roster", STORE, name))
        body = body.sub('"= 0.1.0"', "\"= #{version}\"") if name.end_with?(".gemspec")
        tui["#{STORE}/#{name}"] = body
      end
      tui
    end

    def gemfile(adapter, version)
      "source 'https://rubygems.org'\ngem 'rustyruby-#{adapter}', '= #{version}'\n"
    end
  end
end
