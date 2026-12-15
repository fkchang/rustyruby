require "fileutils"
require_relative "../../spec/verify_ratatui_tutorials"

module RatcnChecks
  def self.build(dir, name, plugin, source)
    path = File.join(dir, name)
    binding = File.join(RatatuiTutorialChecks::ROOT, "experiments/terminal_bindings/bindings", "#{plugin}.rb")
    target = ENV["R2R_RATCN_TARGET_DIR"]
    return build_cached(path, binding, source, File.expand_path(target)) if target && !ENV["R2R_TUTORIAL_CLI"]

    out, err, status = Open3.capture3(*RatatuiTutorialChecks::CLI, "build", "--plugin", binding, source, "--out", path)
    raise "build #{name}: #{out}#{err}" unless status.success?
    path
  end

  def self.build_cached(path, binding, source, target)
    require_relative "../../lib/rustyruby/commands"
    project = "#{path}-cargo"
    compiled = RustyRuby::Commands.program(source, plugins: [binding])
    RustyRuby::Commands.write_cargo_project(compiled, project)
    out, err, status = Open3.capture3({"CARGO_INCREMENTAL" => "0", "CARGO_PROFILE_DEV_DEBUG" => "0"},
      "cargo", "build", "--manifest-path", File.join(project, "Cargo.toml"), "--target-dir", target)
    raise "build #{File.basename(path)}: #{out}#{err}" unless status.success?
    FileUtils.cp(File.join(target, "debug", "rustyruby_program"), path)
    path
  end

  def self.drive(binary)
    RatatuiTutorialChecks.with_session(binary) do |app|
      states = []
      states << app.await("initial cards") { |s, _| s.include?("Ready") && s.include?("□ Release approved") }
      app.key(" ")
      states << app.await("first toggle") { |s, _| s.include?("■ Build approved") && s.include?("□ Release approved") }
      app.key("\t\r")
      states << app.await("first button") { |s, _| s.include?("Reviewing Build") }
      app.key("\t ")
      states << app.await("second toggle") { |s, _| s.include?("■ Release approved") && s.include?("■ Build approved") }
      app.key("\t\r")
      states << app.await("second button") { |s, _| s.include?("Reviewing Release") }
      app.key("\e[Z ")
      states << app.await("back to second toggle") { |s, _| s.include?("□ Release approved") && s.include?("■ Build approved") }
      app.key("q")
      app.finish
      raise "panel did not exit cleanly" unless app.status.success?
      states
    end
  end

  def self.verify_component_sets(dir)
    source_dir = File.join(RatatuiTutorialChecks::ROOT, "experiments/terminal_bindings/component_sets")
    panel = File.join(source_dir, "review.rb")
    scoped = File.join(dir, "scoped.rb")
    File.write(scoped, <<~APP)
      require_relative '#{source_dir}/review_button'
      reviews = 0
      panel do
        review_button 'Release', id: :release do
          on(:review_requested) { reviews = reviews + 1 }
        end
        review_button 'Build', id: :build do
          on(:review_requested) { reviews = reviews + 10 }
        end
        button 'Reset', id: :reset do
          on(:press) { reviews = 0 }
        end
        text "Reviews: \#{reviews}"
      end.run!
    APP
    %w[stream_weaver plain_stream_weaver_panel].each do |set|
      plugin = File.join(RatatuiTutorialChecks::ROOT, "experiments/terminal_bindings/bindings", "#{set}.rb")
      rust, err, status = Open3.capture3(*RatatuiTutorialChecks::CLI, "emit", "--plugin", plugin, panel)
      raise "emit #{set}: #{err}" unless status.success?
      if set == "stream_weaver"
        raise "default button did not use ratcn" unless rust.include?("ratcn::Button::new")
      elsif rust.include?("ratcn::")
        raise "plain panel emitted a ratcn reference"
      end
      [panel, scoped].each do |path|
        binary = build(dir, "#{set}-#{File.basename(path, '.rb')}", set, path)
        RatatuiTutorialChecks.with_session(binary) do |app|
          app.await("custom button") { |s, _| s.include?("Review Release") && s.include?("Reviews: 0") }
          app.key("\r")
          app.await("public event") { |s, _| s.include?("Reviews: 1") }
          if path == scoped
            app.key("\t ")
            app.await("second instance") { |s, _| s.include?("Reviews: 11") }
            app.key("\e[Z")
          end
          app.key(" ")
          expected = path == scoped ? 12 : 2
          app.await("first instance again") { |s, _| s.include?("Reviews: #{expected}") }
          if path == scoped
            app.key("\t\t\r")
            app.await("bare button press") { |s, _| s.include?("Reviews: 0") }
          end
          app.key("q")
          app.finish
          raise "unclean exit for #{set}" unless app.status.success?
        end
      end
    end
    puts "Shared panel passed with ratcn and plain Ratatui: wrapped and bare buttons, scoped events and keyboard activation."
  end

  def self.verify_search(dir)
    source = File.join(RatatuiTutorialChecks::ROOT, "experiments/terminal_bindings/ratcn/searchable_review.rb")
    binary = build(dir, "searchable", "ratcn_stream_weaver", source)
    RatatuiTutorialChecks.with_session(binary) do |app|
      app.await("all choices") { |screen, _| %w[Build Release QA].all? { |label| screen.include?(label) } }
      app.key("zz")
      app.await("empty search") { |screen, _| screen.include?("No matches") && screen.include?("Clear search") }
      app.key("\r")
      app.await("empty Enter does not activate") { |screen, _| screen.include?("No matches") && screen.include?("Ready") }
      app.key("\e")
      app.await("Escape clears search") { |screen, _| screen.include?("Release plan") && screen.include?("Ready") }

      app.key("q")
      app.await("q is searchable") { |screen, _| screen.include?("QA queue") && !screen.include?("Release plan") }
      app.key("\t\e[B\r")
      app.await("filtered choice activates by ID") { |screen, _| screen.include?("Reviewing QA queue") }
      app.key("\t\r")
      app.await("clear button uses the same action") { |screen, _| screen.include?("Release plan") && screen.include?("Reviewing QA queue") }
      app.key("\x03")
      app.finish
      raise "search terminal did not exit cleanly" unless app.status.success?
    end

    RatatuiTutorialChecks.with_session(binary) do |app|
      app.await("ready for arrows") { |screen, _| screen.include?("Release plan") }
      app.key("\t\e[B\e[B\r")
      app.await("two arrows select the second choice") { |screen, _| screen.include?("Reviewing Release plan") }
      app.key("\e[A\r")
      app.await("up selects the first choice") { |screen, _| screen.include?("Reviewing Build checks") }
      app.key("q")
      app.finish
      raise "arrow test did not exit cleanly" unless app.status.success?
    end

    empty = File.join(dir, "empty.rb")
    File.write(empty, "ratcn_panel do\n  searchable :review, choices: {}\nend.run!\n")
    binary = build(dir, "empty-search", "ratcn_stream_weaver", empty)
    RatatuiTutorialChecks.with_session(binary) do |app|
      app.await("empty data") { |screen, _| screen.include?("No records") && !screen.include?("No matches") }
      app.key("\x03")
      app.finish
      raise "empty terminal did not exit cleanly" unless app.status.success?
    end
    puts "Ratcn searchable list passed: distinct empty states, guarded clearing, stable selection and cleanup."
  end

  def self.verify_multiple_searches(dir)
    source = File.join(RatatuiTutorialChecks::ROOT, "experiments/terminal_bindings/ratcn/multiple_searches.rb")
    binary = build(dir, "multiple-searches", "ratcn_stream_weaver", source)
    RatatuiTutorialChecks.with_session(binary) do |app|
      app.await("two pickers") { |s, _| s.include?("Build spare") && s.include?("Release shared") }
      app.key("shared\t\e[B\r")
      app.await("Build scoped action") { |s, _| s.include?("Build accepted") && !s.include?("Build spare") }

      app.key("\t\tmissing")
      app.await("Release no matches") { |s, _| s.include?("No matches") && !s.include?("Release shared") }
      app.key("\e")
      app.await("Escape clears just Release") { |s, _| s.include?("Release shared") && !s.include?("Build spare") }
      app.key("reserve\r")
      app.await("disabled row stays visible without dispatch") do |s, _|
        s.include?("Release reserve") && !s.include?("Release shared") && s.include?("Build accepted")
      end
      app.key("\t\r")
      app.await("Tab skips disabled results to Clear search") { |s, _| s.include?("Release shared") && !s.include?("Build spare") }
      app.key("\t\e[B\e[B\r\r")
      app.await("Release scoped action removes its ID") do |s, _|
        s.include?("Release accepted") && !s.include?("Release shared") && s.include?("Release reserve")
      end

      app.key("nope")
      app.await("focus remains in Release after removal") { |s, _| s.include?("No matches") && !s.include?("Release reserve") }
      app.key("\e")
      app.await("Release cleared after dynamic removal") { |s, _| s.include?("Release reserve") && s.include?("Release accepted") }
      before = app.output.bytesize
      app.key("\e[Z")
      app.await("BackTab changes focus") { |_, raw| raw.bytesize > before }
      app.key("\e")
      app.await("BackTab and Escape clear Build independently") do |s, _|
        s.include?("Build spare") && s.include?("Release reserve") && s.include?("Release accepted")
      end
      app.key("query\t\e[B\r")
      app.await("former widget id remains a public choice id") { |s, _| s.include?("Build query accepted") }
      app.key("\x03")
      app.finish
      raise "multiple picker terminal did not exit cleanly" unless app.status.success?
    end
    puts "Ratcn multiple pickers passed: scoped actions and Escape, live choice removal, disabled results and independent focus."
  end

  def self.verify_search_declarations(dir)
    binding = File.join(RatatuiTutorialChecks::ROOT, "experiments/terminal_bindings/bindings/ratcn_stream_weaver.rb")
    cases = {
      "searchable :review, choices: labels" => "choices: expects a literal hash or local hash variable",
      "searchable :review, choices: { build: 'One', build: 'Two' }" => "require unique symbol IDs",
      "searchable :review, choices: {}\n  searchable :review, choices: {}" => "duplicate searchable picker ID",
      "searchable :review, choices: { build: 'One' }, disabled: [:other]" => "unknown literal choice"
    }
    cases.each do |declaration, reason|
      source = File.join(dir, "invalid_search.rb")
      File.write(source, "ratcn_panel do\n  #{declaration}\nend.run!\n")
      _out, error, status = Open3.capture3(*RatatuiTutorialChecks::CLI, "emit", "--plugin", binding, source)
      raise "missing searchable diagnostic: #{error}" if status.success? ||
        !error.match?(/invalid_search\.rb:[23]:/) || !error.include?(reason)
    end
  end

  def self.verify_confirmation_declarations(dir)
    binding = File.join(RatatuiTutorialChecks::ROOT, "experiments/terminal_bindings/bindings/ratcn_stream_weaver.rb")
    first = "confirm_dialog :approval, on: 'review', title: 'Review approval?'"
    cases = {
      "confirm_dialog :approval, on: 'other', title: 'Other?'" => "duplicate confirmation dialog ID",
      "confirm_dialog :release, on: 'review', title: 'Other?'" => "duplicate confirmation trigger",
      "confirm_dialog :release, on: 'approval.confirm', title: 'Release?'" => "confirmation outcome cannot trigger a dialog",
      "on_action('review') { puts 'unexpected' }" => "confirmation trigger cannot also have an on_action handler",
      "confirm_dialog :release, on: 'quit', title: 'Quit?'" => "requires a nonempty on: action and title:"
    }
    cases.each do |declaration, reason|
      source = File.join(dir, "invalid_dialog.rb")
      File.write(source, "ratcn_panel do\n  #{first}\n  #{declaration}\nend.run!\n")
      _out, error, status = Open3.capture3(*RatatuiTutorialChecks::CLI, "emit", "--plugin", binding, source)
      raise "missing confirmation diagnostic: #{error}" if status.success? ||
        !error.match?(/invalid_dialog\.rb:3:/) || !error.include?(reason)
    end
  end

  def self.verify_input_declarations(dir)
    binding = File.join(RatatuiTutorialChecks::ROOT, "experiments/terminal_bindings/bindings/ratcn_stream_weaver.rb")
    cases = {
      "input :name, value: 'default'" => "value: must name a local String",
      "input :name, value: value, submit: 'quit'" => "submit: requires a nonempty action outside reserved outcomes",
      "confirm_dialog :discard, on: 'clear', title: 'Clear?'\n  input :name, value: value, submit: 'discard.confirm'" =>
        "submit: requires a nonempty action outside reserved outcomes",
      "input :name, value: value\n  input :name, value: value" => "duplicate input ID",
      "textarea :note, value: 'default'" => "value: must name a local String",
      "textarea :note, value: value, submit: 'send'" => "textarea accepts distinct value:, placeholder:, rows: options",
      "textarea :note, value: value, rows: 0" => "textarea rows: expects an integer from 1 through 65535",
      "textarea :note, value: value, rows: 65536" => "textarea rows: expects an integer from 1 through 65535",
      "input :name, value: value\n  textarea :name, value: value" => "duplicate input ID"
    }
    cases.each do |declaration, reason|
      source = File.join(dir, "invalid_input.rb")
      File.write(source, "value = ''\nratcn_panel do\n  #{declaration}\nend.run!\n")
      _out, error, status = Open3.capture3(*RatatuiTutorialChecks::CLI, "emit", "--plugin", binding, source)
      raise "missing input diagnostic: #{error}" if status.success? ||
        !error.match?(/invalid_input\.rb:[34]:/) || !error.include?(reason)
    end
  end

  def self.verify_picker_runtime_errors(dir)
    card = File.join(RatatuiTutorialChecks::ROOT, "experiments/terminal_bindings/ratcn/review_card")
    collision = <<~RUBY
      require_relative '#{card}'
      ratcn_panel do
        mount review_card('release', 'Release', false)
        searchable :release, choices: { review: 'Search review' }
      end.run!
    RUBY
    invalid_label = <<~'RUBY'
      choices = { 'release' => "Line one\nLine two" }
      ratcn_panel do
        searchable :review, choices: choices
      end.run!
    RUBY
    controls = File.join(RatatuiTutorialChecks::ROOT, "experiments/terminal_bindings/ratcn/controls")
    mounted_outcome = <<~RUBY
      require_relative '#{controls}'
      def actions()
        [button('release.confirm', 'Direct confirm')]
      end
      ratcn_panel do
        mount actions()
        confirm_dialog :release, on: 'review', title: 'Review release?'
      end.run!
    RUBY
    picker_outcome = <<~'RUBY'
      outcomes = { 'cancel' => 'Direct cancel' }
      ratcn_panel do
        searchable :release, choices: outcomes
        confirm_dialog :release, on: 'review', title: 'Review release?'
      end.run!
    RUBY
    input_collision = <<~RUBY
      require_relative '#{controls}'
      value = ''
      def actions()
        [button('name', 'Duplicate input ID')]
      end
      ratcn_panel do
        mount actions()
        input :name, value: value
      end.run!
    RUBY
    invalid_multiline = <<~'RUBY'
      value = "first\e[31msecond"
      ratcn_panel do
        textarea :unsafe, value: value
      end.run!
    RUBY
    [
      ["picker-collision", collision, 'duplicate control ID: "release.review"'],
      ["invalid-choice", invalid_label, 'invalid searchable choice in "review": "release"'],
      ["mounted-outcome", mounted_outcome, 'duplicate control ID: "release.confirm"'],
      ["picker-outcome", picker_outcome, 'duplicate control ID: "release.cancel"'],
      ["input-collision", input_collision, 'reserved, empty or duplicate control ID: "name"'],
      ["textarea-controls", invalid_multiline, 'textarea "unsafe" needs a positive row count and text without control characters']
    ].each do |name, body, expected|
      source = File.join(dir, "#{name}.rb")
      File.write(source, body)
      binary = build(dir, name, "ratcn_stream_weaver", source)
      RatatuiTutorialChecks.with_session(binary) do |app|
        error = app.finish
        raise "expected #{expected} after terminal cleanup: #{error}" if app.status.success? || !error.include?(expected)
      end
    end
  end

  def self.verify_scroll_limit(dir)
    source = File.join(dir, "wide-panel.rb")
    text = 280.times.map { |index| "  text 'Panel note #{index}'" }.join("\n")
    File.write(source, "ratcn_panel do\n#{text}\nend.run!\n")
    binary = build(dir, "wide-panel", "ratcn_stream_weaver", source)
    RatatuiTutorialChecks.with_session(binary, rows: 7, columns: 64) do |app|
      app.await("bounded tall panel draws") { |screen, _| screen.include?("Panel note 0") }
      app.key("\e[6~")
      app.await("page key works with text only") { |screen, _| screen.include?("Panel note 7") && !screen.include?("Panel note 0") }
      app.resize(7, 1000)
      error = app.finish
      if app.status.success? || !error.include?("panel exceeds Ratcn's scrolling limit")
        raise "wide resize did not report the panel limit after cleanup: #{error}"
      end
      unless app.output.include?("\e[?1006h") && app.output.include?("\e[?1006l")
        raise "mouse reporting was not restored after the panel error"
      end
    end
  end

  def self.verify
    examples = File.join(RatatuiTutorialChecks::ROOT, "experiments/terminal_bindings/ratcn")
    # Component descriptions can also be exercised as Ruby, before any render.
    code = <<~'RUBY'
      require_relative "review_card"
      expected = [
        ["checkbox", "deploy.approved", "Ship approved", true],
        ["button", "deploy.review", "Review Ship", false]
      ]
      abort "review card contract changed" unless review_card("deploy", "Ship", true).map(&:to_h).map(&:values) == expected
    RUBY
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", code, chdir: examples)
    raise "CRuby review card: #{out}#{err}" unless status.success?

    Dir.mktmpdir("ratcn-panels") do |dir|
      verify_multiple_searches(dir)
      verify_search_declarations(dir)
      verify_confirmation_declarations(dir)
      verify_input_declarations(dir)
      verify_picker_runtime_errors(dir)
      verify_search(dir)
      verify_scroll_limit(dir)
      verify_component_sets(dir)
      screens = {"direct" => "ratcn", "stream_weaver" => "ratcn_stream_weaver"}.map do |name, plugin|
        drive(build(dir, name, plugin, File.join(examples, "#{name}.rb")))
      end
      raise "direct and DSL frames differ" unless screens[0] == screens[1]

      clash = File.join(dir, "clash.rb")
      File.write(clash, <<~APP)
        require_relative '#{examples}/review_card'
        ratcn_panel do
          mount review_card('same', 'First', false)
          mount review_card('same', 'Second', true)
        end.run!
      APP
      binary = build(dir, "duplicate", "ratcn_stream_weaver", clash)
      RatatuiTutorialChecks.with_session(binary) do |app|
        error = app.finish
        raise "expected duplicate ID diagnostic: #{error}" unless
          !app.status.success? && error.include?("duplicate control ID")
      end
    end
    puts "Ratcn component specs passed: two mounted instances, checkbox and button routing, focus traversal, duplicate IDs and terminal cleanup."
  end
end

RatcnChecks.verify if $PROGRAM_NAME == __FILE__
