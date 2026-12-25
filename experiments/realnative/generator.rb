require "erb"
require "fileutils"
require "digest"
require "json"
require "open3"
require_relative "../../lib/rustyruby/program"
require_relative "../../examples/project_manager/resource"

module RustyRubyRealNative
  REVISION = "b72da509c7fea675867ba1c30bc4ec74dd751da1"
  class Screen
    attr_reader :name, :logic, :title_text, :items

    def initialize(name, logic, &block)
      @name, @logic, @items = name, logic, []
      instance_eval(&block)
    end

    def title(value) = @title_text = value
    def label(field, style:) = @items << [:label, field, style]
    def button(text, event:, enabled: nil) = @items << [:button, text, event, enabled]
  end

  class Screens
    attr_reader :screens, :tabs
    def initialize
      @screens = []
      @tabs = []
    end
    def screen(name, logic:, &block) = @screens << Screen.new(name, logic, &block)
    def tab(name, title:) = @tabs << [name, title]
  end

  def self.upstream
    path = ENV.fetch("REALNATIVE_ROOT")
    actual, status = Open3.capture2("git", "-C", path, "rev-parse", "HEAD")
    raise "RealNative checkout must be #{REVISION}" unless status.success? && actual.strip == REVISION
    path
  end

  def self.generate(output, screen_path: File.join(__dir__, "screen.rb"))
    upstream
    files = Generator.new(screen_path).files
    manifest = File.join(output, ".rustyruby-generated.json")
    verify_output(output, manifest, files.keys)
    files.each do |relative, contents|
      path = File.join(output, relative)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, contents)
    end
    hashes = files.transform_values { |contents| Digest::SHA256.hexdigest(contents) }
    File.write(manifest, JSON.pretty_generate(hashes) + "\n")
    files.keys
  end

  def self.verify_output(output, manifest, filenames)
    previous = File.file?(manifest) ? JSON.parse(File.read(manifest)) : {}
    filenames.each do |relative|
      path = File.join(output, relative)
      next unless File.exist?(path)
      next if previous[relative] == Digest::SHA256.file(path).hexdigest

      raise "refusing to overwrite changed or untracked file: #{path}"
    end
  end

  class Generator
    def initialize(screen_path)
      @definition = Screens.new
      @definition.instance_eval(File.read(screen_path), screen_path)
      raise "expected one counter screen" unless @definition.screens.map(&:name) == [:counter]
      raise "expected counter and tasks tabs" unless @definition.tabs.map(&:first) == %i[counter tasks]
      @counter_screen = @definition.screens.first
      @logic = @counter_screen.logic
      raise ArgumentError, "invalid counter logic name: use :Counter or :Tally" unless %i[Counter Tally].include?(@logic)
      load_tasks(ProjectManager::RESOURCE)
    end

    def files
      {
        "Cargo.toml" => template("Cargo.toml"),
        "realnative.toml" => template("realnative.toml"),
        "app-ui/Cargo.toml" => template("app-ui.Cargo.toml"),
        "app-logic/Cargo.toml" => template("app-logic.Cargo.toml"),
        "app-ui/src/lib.rs" => render("ui.rs.erb"),
        "app-logic/src/lib.rs" => render("logic.rs.erb"),
        "locales/en.json" => "{}\n",
      }
    end

    private

    def load_tasks(resource)
      @fields = resource.fields
      @resource_screen = resource.screen
      @seeds = resource.rows
      expected = %i[title project assignee status]
      raise "unsupported resource" unless resource.model == "Task" && resource.table == "tasks"
      raise "unsupported task fields" unless @fields.map(&:name) == expected + [:priority]
      raise "expected text fields" unless @fields.first(expected.size).all? { |field| field.type == :string }
      raise "expected nonnegative priority" unless @fields.last.type == :integer && @fields.last.min == 0
      raise "unsupported search fields" unless @resource_screen.search_fields == expected
    end

    def increment
      source = RustyRuby::Program.new(File.join(__dir__, "counter.rb")).compile.source
      source[/fn rule_increment\(.*?\n\}/m] or raise "RustyRuby increment missing"
    end

    def template(name) = File.read(File.join(__dir__, "templates", name))

    def render(name)
      ERB.new(template(name), trim_mode: "-").result(binding)
    end
  end
end

RustyRubyRealNative.generate(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
