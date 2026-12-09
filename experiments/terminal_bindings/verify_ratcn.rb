require "fileutils"
require_relative "../../spec/verify_ratatui_tutorials"

module RatcnChecks
  def self.build(dir, name, plugin, source)
    path = File.join(dir, name)
    out, err, status = Open3.capture3(*RatatuiTutorialChecks::CLI, "build", "--plugin",
      File.join(RatatuiTutorialChecks::ROOT, "experiments/terminal_bindings/bindings", "#{plugin}.rb"), source, "--out", path)
    raise "build #{name}: #{out}#{err}" unless status.success?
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
