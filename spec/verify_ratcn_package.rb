require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "verify_ratatui_tutorials"

module RatcnPackageChecks
  ROOT = File.expand_path("..", __dir__)
  RUBY = RbConfig.ruby
  GEM = File.join(File.dirname(RUBY), "gem")
  ARCHIVES = %w[bundler-4.1.0 io-console-0.9.5 reline-0.7.0 prism-1.9.0].freeze

  def self.run(environment, directory, *command)
    output, error, status = Open3.capture3(environment, *command, chdir: directory)
    raise "#{command.join(' ')} failed (#{status.exitstatus}):\n#{output}#{error}" unless status.success?
    output
  end

  def self.stage(root)
    app = File.join(root, "app")
    gems = File.join(root, "gems")
    FileUtils.mkdir_p([app, gems])
    FileUtils.cp_r(File.join(ROOT, "examples/ratcn_review/."), app)

    core = File.join(root, "rustyruby-0.0.1.gem")
    ratcn = File.join(root, "rustyruby-ratcn-0.1.0.gem")
    run({}, ROOT, RUBY, GEM, "build", "rustyruby.gemspec", "--output", core)
    run({}, File.join(ROOT, "packages/rustyruby-ratcn"), RUBY, GEM, "build", "rustyruby-ratcn.gemspec", "--output", ratcn)

    caches = [ENV["R2R_RATCN_GEM_CACHE"], *Gem.path.map { |path| File.join(path, "cache") }].compact
    dependencies = ARCHIVES.map do |name|
      caches.map { |cache| File.join(cache, "#{name}.gem") }.find { |path| File.file?(path) } ||
        raise("missing cached #{name}.gem; set R2R_RATCN_GEM_CACHE to its directory")
    end
    environment = ENV.keys.grep(/\ABUNDLE_/).to_h { |key| [key, nil] }.merge(
      "GEM_HOME" => gems, "GEM_PATH" => gems, "RUBYLIB" => nil, "RUBYOPT" => nil,
      "BUNDLE_IGNORE_CONFIG" => "true"
    )
    run(environment, root, RUBY, GEM, "install", "--local", "--no-document",
      *dependencies, core, ratcn)
    [app, environment, File.join(gems, "bin")]
  end

  def self.generate_project(root, app, environment, source: "app.rb")
    project = File.join(root, "#{File.basename(source, ".rb")}-cargo-project")
    code = <<~'RUBY'
      require "digest"
      require "rustyruby/commands"
      abort "legacy Ratatui gem installed" unless Gem::Specification.find_all_by_name("rustyruby-ratatui").empty?
      compiled = RustyRuby::Commands.program(ARGV.fetch(0))
      unless compiled.dependencies["ratatui"] == "=0.30.2" &&
          compiled.dependencies.dig("ratcn", :version) == "=0.1.1"
        abort "unexpected Rust dependency graph: #{compiled.dependencies.inspect}"
      end
      RustyRuby::Commands.write_cargo_project(compiled, ARGV.fetch(1))
      puts Digest::SHA256.hexdigest(JSON.generate(compiled.dependencies.sort))[0, 20]
    RUBY
    graph = run(environment, app, RUBY, "-e", code, source, project).strip
    [project, graph]
  end

  def self.verify
    Dir.mktmpdir("rustyruby-ratcn-package-") do |root|
      app, environment, bin = stage(root)
      run(environment, app, RUBY, File.join(bin, "bundle"), "check")
      cli_source = run(environment, app, RUBY, File.join(bin, "rustyrb"), "emit", "app.rb")
      unless cli_source.include?("mod ratcn_panel") && !cli_source.include?(ROOT)
        raise "installed CLI did not resolve the packaged panel binding"
      end
      run(environment, app, RUBY, File.join(bin, "rustyrb"), "emit", "form.rb")
      run(environment, app, RUBY, File.join(bin, "rustyrb"), "emit", "multiline.rb")
      puts "Installed CLI resolved require 'rustyruby/ratcn' outside the checkout."

      native = build_native(root, app, environment, "app.rb")
      verify_pty(native)
      verify_scroll_pty(native)
      verify_mouse_pty(native)
      retain_binary(native, ENV["R2R_RATCN_DEMO_BINARY"])
      form = build_native(root, app, environment, "form.rb")
      verify_form_pty(form)
      retain_binary(form, ENV["R2R_RATCN_FORM_BINARY"])
      multiline = build_native(root, app, environment, "multiline.rb")
      verify_textarea_pty(multiline)
      retain_binary(multiline, ENV["R2R_RATCN_TEXTAREA_BINARY"])
    end
  end

  def self.build_native(root, app, environment, source)
    project, graph = generate_project(root, app, environment, source: source)
    FileUtils.cp(File.join(app, "rustyruby-locks", "#{graph}.lock"), File.join(project, "Cargo.lock"))
    target = File.expand_path(ENV.fetch("R2R_RATCN_TARGET_DIR", File.join(root, "cargo-target")))
    run(environment.merge("CARGO_INCREMENTAL" => "0", "CARGO_PROFILE_DEV_DEBUG" => "0"),
      project, "cargo", "build", "--locked", "--target-dir", target)
    native = File.join(root, "#{File.basename(source, ".rb")}-native")
    FileUtils.cp(File.join(target, "debug", "rustyruby_program"), native)
    native
  end

  def self.retain_binary(native, destination)
    return unless destination
    FileUtils.mkdir_p(File.dirname(destination))
    FileUtils.cp(native, destination)
    puts "Verified demo: #{File.expand_path(destination)}"
  end

  def self.verify_form_pty(native)
    RatatuiTutorialChecks.with_session(native) do |app|
      app.await("empty form") { |screen, _| screen.include?("Name") && screen.include?("Note") }
      app.key("  \r")
      app.await("whitespace rejected and retained") { |screen, _| screen.include?("Name cannot be blank (2 characters)") }
      app.key("\e[H\e[3~\e[3~Caféq " + "\e[D" * 3 + "X")
      app.await("middle-of-Unicode editing") { |screen, _| screen.include?("CafXéq") }

      click(app, "Review note")
      app.key("draft.confirm")
      app.await("clicked note holds action-like text as data") do |screen, _|
        screen.include?("draft.confirm") && screen.include?("Name cannot be blank")
      end
      click(app, "Submit")
      app.await("button submits the same Ruby values") { |screen, _| screen.include?("Submitted [CafXéq ] / [draft.confirm]") }
      click(app, "Clear draft")
      app.await("clear confirmation opens") { |screen, _| screen.include?("Clear both fields?") }
      previous = app.output.bytesize
      app.resize(9, 64)
      app.await("modal redraws on resize") { |screen, raw| raw.bytesize > previous && screen.include?("Clear both fields?") }
      app.key("q\e")
      app.await("Escape keeps both drafts") do |screen, _|
        !screen.include?("Clear both fields?") && screen.include?("Draft kept") &&
          screen.include?("CafXéq") && screen.include?("draft.confirm")
      end

      app.key("\e[Z\e[Z\e[ZY\r")
      app.await("retained caret and Enter submit") { |screen, _| screen.include?("Submitted [CafXYéq ] / [draft.confirm]") }
      app.key("\t\t\t\r")
      app.await("clear reopens by keyboard") { |screen, _| screen.include?("Clear both fields?") }
      app.key("\t\r")
      app.await("confirmed clear resets Ruby variables and input widgets") do |screen, _|
        screen.include?("Draft cleared") && screen.include?("Name") && screen.include?("Note") &&
          !screen.include?("CafXYéq") && !screen.include?("draft.confirm")
      end
      finish_mouse_pty(app)
    end
    RatatuiTutorialChecks.with_session(native, rows: 4, columns: 70) do |app|
      app.await("short form starts at Name") { |screen, _| screen.include?("Your name") }
      app.key("\e[6~")
      app.await("paged form hides the focused input") { |screen, _| screen.include?("Ready") && !screen.include?("Your name") }
      app.key("\r")
      app.await("first Enter reveals the input") { |screen, _| screen.include?("Your name") }
      app.key("\e[6~")
      app.await("hidden Enter did not submit") { |screen, _| screen.include?("Ready") && !screen.include?("Name cannot be blank") }
      finish_mouse_pty(app)
    end
    puts "Installed Ratcn passed bound inputs, Unicode/caret retention, scoped validation, confirmed clear, and mouse/keyboard focus."
  end

  def self.verify_textarea_pty(native)
    RatatuiTutorialChecks.with_session(native, rows: 24, columns: 110) do |app|
      app.await("blank multiline field") { |s, _| s.include?("Type review notes") }
      app.key("  \r \t\r")
      app.await("whitespace validation keeps the exact blank draft") { |s, _| s.include?('Note cannot be blank. Draft: [  \n ]') }
      click(app, "Clear note")
      app.await("clear whitespace confirmation") { |s, _| s.include?("Clear this note?") }
      app.key("\t\r")
      app.await("blank draft reset") { |s, _| s.include?("Draft cleared") && s.include?("Type review notes") }

      click(app, "Type review notes")
      app.key("Caféq \rline two\rline three\rlast line\rline five")
      app.await("five lines scroll within the editor") { |s, _| s.include?("line five") && !s.include?("Caféq") }
      app.key("\e[D" * 4)
      click(app, "Clear note")
      app.await("clear multiline confirmation") { |s, _| s.include?("Clear this note?") }
      previous = app.output.bytesize
      app.resize(10, 104)
      app.await("multiline dialog resizes") { |s, raw| raw.bytesize > previous && s.include?("Clear this note?") }
      app.key("\e")
      app.await("cancel keeps multiline draft") { |s, _| s.include?("Draft kept") && s.include?("line five") }
      app.key("\e[Z\e[ZX")
      app.await("caret retained on the fifth line") { |s, _| s.include?("line Xfive") }
      app.key("\t\r")
      app.await("explicit submit echoes exact multiline value") do |s, _|
        s.include?('Submitted [Caféq \nline two\nline three\nlast line\nline Xfive]')
      end
      app.key("\t\r\t\r")
      app.await("confirmed reset updates the retained editor") do |s, _|
        s.include?("Type review notes") && s.include?("Draft cleared") && !s.include?("line Xfive")
      end
      finish_mouse_pty(app)
    end

    RatatuiTutorialChecks.with_session(native, rows: 4, columns: 34) do |app|
      app.await("multiline editor fits short terminal") { |s, _| s.include?("Type review notes") }
      app.key("headmark" + "x" * 170 + "tailmark")
      app.await("wrapped line follows its caret") { |s, _| s.include?("tailmark") && !s.include?("headmark") }
      app.key("\e[H")
      app.await("Home follows to start of the long line") { |s, _| s.include?("headmark") && !s.include?("tailmark") }
      app.key("\t")
      app.await("Tab reveals Submit outside the small editor viewport") { |s, _| s.include?("Submit note") }
      app.key("\e[Z")
      app.await("BackTab restores the textarea and same caret") { |s, _| s.include?("headmark") && !s.include?("tailmark") }
      finish_mouse_pty(app)
    end
    puts "Installed Ratcn passed multiline editing, viewport and wrap focus, exact submission, and confirmed reset."
  end

  def self.mouse_point(app, label, after: nil)
    lines = app.screen.lines
    from = after ? lines.index { |line| line.include?(after) }.to_i + 1 : 0
    y = (from...lines.size).find { |row| lines[row].include?(label) }
    raise "mouse target #{label.inspect} is missing" unless y
    [lines[y].index(label) + 1, y + 1]
  end

  def self.mouse_report(app, point, kind)
    x, y = point
    app.key("\e[<#{kind == :drag ? 32 : 0};#{x};#{y}#{kind == :up ? 'm' : 'M'}")
  end

  def self.click(app, label, after: nil)
    point = mouse_point(app, label, after: after)
    mouse_report(app, point, :down)
    mouse_report(app, point, :up)
  end

  def self.mouse_redraw(app, label, events: 1)
    before = app.output.bytesize
    yield
    app.await(label) { |_, raw| raw.byteslice(before..).scan("\e[?25l").size >= events }
  end

  def self.finish_mouse_pty(app)
    app.key("\x03")
    app.finish
    modes = [1000, 1002, 1003, 1006, 1015]
    unless app.status.success? && modes.all? { |mode| app.output.include?("\e[?#{mode}h") && app.output.include?("\e[?#{mode}l") }
      raise "mouse reporting was not restored on exit"
    end
  end

  def self.verify_mouse_pty(native)
    RatatuiTutorialChecks.with_session(native) do |app|
      app.await("mouse demo starts unchecked") { |s, _| s.include?("□ Approved") }
      checkbox = mouse_point(app, "Approved")
      pressed = mouse_redraw(app, "checkbox press does not toggle") { mouse_report(app, checkbox, :down) }
      raise "checkbox toggled on mouse down" unless pressed.include?("□ Approved")
      mouse_report(app, checkbox, :up)
      app.await("SGR click toggles checkbox", seconds: 2) { |s, _| s.include?("■ Approved") }
      frame = mouse_redraw(app, "orphan release") { mouse_report(app, checkbox, :up) }
      raise "orphan release toggled the checkbox" unless frame.include?("■ Approved")

      mouse_redraw(app, "second checkbox press") { mouse_report(app, checkbox, :down) }
      mouse_redraw(app, "resize with mouse button held") { app.resize(25, 78) }
      frame = mouse_redraw(app, "release after resize") { mouse_report(app, checkbox, :up) }
      raise "stale release toggled the checkbox" unless frame.include?("■ Approved")

      button = mouse_point(app, "Review approval")
      mouse_redraw(app, "drag starts on checkbox") { mouse_report(app, checkbox, :down) }
      frame = mouse_redraw(app, "drag release on a different control", events: 2) do
        mouse_report(app, button, :drag)
        mouse_report(app, button, :up)
      end
      raise "drag activated a control" unless frame.include?("■ Approved") && !frame.include?("Review approval?")

      click(app, "Review approval")
      app.await("click opens approval dialog") { |s, _| s.include?("Review approval?") }
      frame = mouse_redraw(app, "modal captures click behind it", events: 2) { click(app, "Approved") }
      raise "click leaked behind the modal" unless frame.include?("■ Approved") && frame.include?("Review approval?")
      click(app, "Cancel")
      app.await("mouse Cancel restores button focus") { |s, _| s.include?("Approval review cancelled") && !s.include?("Review approval?") }
      app.key("\r")
      app.await("keyboard reopens clicked button") { |s, _| s.include?("Review approval?") }
      click(app, "Confirm")
      app.await("mouse Confirm commits approval") { |s, _| s.include?("Approval reviewed") && !s.include?("Review approval?") }

      mouse_redraw(app, "disabled Clear search receives a click", events: 2) { click(app, "Clear search", after: "Release review") }
      app.key("\tzz")
      app.await("disabled button leaves keyboard focus on approval") do |s, _|
        s.include?("No matches") && !s.include?("Build shared") && s.include?("Release shared")
      end
      app.key("\e")
      app.await("Build search restored") { |s, _| s.include?("Build shared") }

      frame = mouse_redraw(app, "disabled release row remains unselected", events: 2) { click(app, "Release reserve") }
      raise "disabled row changed selection" unless frame.include?("○ Release reserve") && frame.include?("Approval reviewed")
      click(app, "Search choices", after: "Release review")
      app.key("shared")
      app.await("clicked Release input accepts keyboard filtering") do |s, _|
        s.include?("Release shared") && !s.include?("Release reserve")
      end
      click(app, "Release shared")
      app.await("filtered row opens Release confirmation") { |s, _| s.include?("Accept release?") }
      click(app, "Cancel")
      app.await("Release cancelled once") { |s, _| s.include?("Release cancelled 1") && s.include?("○ Release shared") }
      click(app, "Release shared")
      app.await("the same Release row reopens") { |s, _| s.include?("Accept release?") }
      click(app, "Confirm")
      app.await("mouse release removes only confirmed row") { |s, _| s.include?("Release accepted") && !s.include?("Release shared") }
      finish_mouse_pty(app)
    end

    RatatuiTutorialChecks.with_session(native, rows: 7, columns: 72) do |app|
      app.await("mouse overflow starts at top") { |s, _| s.include?("□ Approved") }
      app.key("\e[6~")
      app.await("paged viewport clips part of Build choices") { |s, _| s.include?("Build Windows") && !s.include?("Build shared") }
      point = mouse_point(app, "Build Windows")
      frame = mouse_redraw(app, "mouse down keeps the target in place") { mouse_report(app, point, :down) }
      raise "focus moved the pressed row" unless frame.lines[point[1] - 1].include?("Build Windows")
      mouse_report(app, point, :up)
      app.key("\t\t\t" + "\e[6~" * 2)
      app.await("same scrolled row dispatches") { |s, _| s.include?("Build Windows accepted") }
      finish_mouse_pty(app)
    end
    puts "Installed Ratcn passed SGR clicks, stale-release isolation, scrolled and filtered row identity, modal capture, and mouse cleanup."
  end

  def self.verify_scroll_pty(native)
    RatatuiTutorialChecks.with_session(native, rows: 7, columns: 72) do |app|
      app.await("small panel starts at Approved") { |screen, _| screen.include?("□ Approved") }
      app.key("\e[6~" * 3)
      app.await("manual paging reaches the static tail") do |screen, _|
        screen.include?("Ctrl-C quits.") && !screen.include?("Approved")
      end
      app.key("\e[5~")
      app.await("PageUp returns toward the review controls") do |screen, _|
        screen.include?("Release shared") && !screen.include?("Ctrl-C quits.")
      end
      app.key("\e[6~")
      app.await("manual page down again") { |screen, _| screen.include?("Ctrl-C quits.") }
      app.key(" ")
      app.await("activation reveals a hidden control without dispatch") { |screen, _| screen.include?("□ Approved") }
      app.key("\e[Z")
      app.await("reverse wrap reveals offscreen Release results") { |screen, _| screen.include?("Release shared") }
      app.key("\e[Zshared\t\e[B\r")
      app.await("offscreen filtered choice opens confirmation") { |screen, _| screen.include?("Accept release?") }
      previous = app.output.bytesize
      app.resize(9, 62)
      app.await("confirmation redraws in the resized viewport") do |screen, raw|
        raw.bytesize > previous && screen.include?("Accept release?") && screen.include?("Cancel")
      end
      app.key("q\e[6~\e")
      app.await("Escape restores the scrolled list") do |screen, _|
        !screen.include?("Accept release?") && screen.include?("○ Release shared") &&
          screen.lines.any? { |line| line.match?(/\Ashared\s*[║█]?\s*\z/) }
      end
      app.key("\r")
      app.await("restored Release list is still focused") { |screen, _| screen.include?("Accept release?") }
      app.key("\t\r")
      app.await("confirmed row disappears") { |screen, _| !screen.include?("Accept release?") && !screen.include?("Release shared") }
      app.await("removed choice leaves its focused query in view") do |screen, _|
        !screen.include?("Accept release?") && screen.lines.any? { |line| line.match?(/\Ashared\s*[║█]?\s*\z/) }
      end
      app.key("\e")
      app.await("Release query clears") { |screen, _| screen.include?("Release reserve") }
      app.key("reserve")
      app.await("disabled-only picker restores search focus") { |screen, _| screen.lines.any? { |line| line.match?(/\Areserve\s*[║█]?\s*\z/) } }
      app.key("\x03")
      app.finish
      raise "scrolling panel did not exit cleanly" unless app.status.success?
    end

    RatatuiTutorialChecks.with_session(native, rows: 5, columns: 64) do |app|
      app.await("small viewport shows Build heading") { |screen, _| screen.include?("Build review") }
      app.key("\t\t\t" + "\e[B" * 8)
      app.await("long result list scrolls to its cursor") { |screen, _| screen.include?("Build nightly") }
      previous = app.output.bytesize
      app.resize(4, 58)
      app.await("focused long list keeps its cursor visible after resize") do |screen, raw|
        raw.bytesize > previous && screen.include?("Build nightly")
      end
      app.key("\x03")
      app.finish
      raise "long-list panel did not exit cleanly" unless app.status.success?
    end
    puts "Installed Ratcn passed small-terminal paging, focus-following, dialog resize, and long-list scrolling."
  end

  def self.verify_pty(native)
    RatatuiTutorialChecks.with_session(native) do |app|
      app.await("packaged app draws controls and choices") do |screen, _|
        screen.include?("□ Approved") && screen.include?("Build spare") && screen.include?("Release shared")
      end
      app.key(" ")
      app.await("packaged checkbox") { |screen, _| screen.include?("■ Approved") }
      app.key("\t\r")
      app.await("mounted button opens its dialog") { |screen, _| screen.include?("Review approval?") }
      app.key(" ")
      app.await("Space uses default Cancel") do |screen, _|
        screen.include?("Approval review cancelled") && !screen.include?("Review approval?") && screen.include?("■ Approved")
      end
      app.key("\r")
      app.await("cancel restored exact mounted-button focus") { |screen, _| screen.include?("Review approval?") }
      app.key("\e[Z\r")
      app.await("BackTab wraps to Confirm") { |screen, _| screen.include?("Approval reviewed") && !screen.include?("Review approval?") }

      app.key("\tzz")
      app.await("packaged filter empty state") { |screen, _| screen.include?("No matches") && !screen.include?("Build shared") }
      app.key("\e")
      app.await("packaged scoped Escape") { |screen, _| screen.include?("Build shared") }
      app.key("shared\t\e[B\r")
      app.await("packaged literal choice") { |screen, _| screen.include?("Build accepted") && !screen.include?("Build spare") }

      app.key("\t\tshared\t\e[B\r")
      app.await("release picker opens its dialog") { |screen, _| screen.include?("Accept release?") }
      app.key("q\e[A\e[B\t\e[Zq")
      app.key("\e")
      app.await("Escape cancels without leaking keys") do |screen, _|
        screen.include?("Release cancelled 1") && !screen.include?("Accept release?") &&
          screen.include?("○ Release shared") && screen.include?("■ Approved") &&
          !screen.include?("Build spare") && !screen.include?("sharedq")
      end
      app.key("\r\r")
      app.await("focus returns to Release choice and double Enter cancels") do |screen, _|
        screen.include?("Release cancelled 2") && !screen.include?("Accept release?") && screen.include?("○ Release shared")
      end
      app.key("\r")
      app.await("release can reopen after cancellation") { |screen, _| screen.include?("Accept release?") }
      app.key("\t ")
      app.await("confirm changes only the runtime Release list") do |screen, _|
        screen.include?("Release accepted") && !screen.include?("Release shared") && screen.include?("■ Approved")
      end
      app.key("\x03")
      app.finish
      raise "installed Ratcn app did not exit cleanly" unless app.status.success?
    end
    RatatuiTutorialChecks.with_session(native) do |app|
      app.await("ready to quit from a modal") { |screen, _| screen.include?("Review approval") }
      app.key("\t\r")
      app.await("approval dialog before Ctrl-C") { |screen, _| screen.include?("Review approval?") }
      app.key("\x03")
      app.finish
      raise "Ctrl-C did not quit a modal cleanly" unless app.status.success?
    end
    puts "Installed Ratcn passed scoped confirmation, cancel/default/escape, modal focus containment, and terminal cleanup."
  end
end

RatcnPackageChecks.verify if $PROGRAM_NAME == __FILE__
