require_relative "verify_ratcn_package"

module RatcnRosterChecks
  def self.verify
    Dir.mktmpdir("rustyruby-ratcn-roster-") do |root|
      _, environment, bin = RatcnPackageChecks.stage(root)
      app = File.join(root, "roster")
      FileUtils.mkdir_p(app)
      FileUtils.cp_r(File.join(RatcnPackageChecks::ROOT, "examples/ratcn_roster/."), app)
      RatcnPackageChecks.run(environment, app, RbConfig.ruby, File.join(bin, "bundle"), "check")
      RatcnPackageChecks.run(environment, app, RbConfig.ruby, File.join(bin, "rustyrb"), "emit", "app.rb")
      native = RatcnPackageChecks.build_native(root, app, environment, "app.rb")
      verify_pty(native)
      RatcnPackageChecks.retain_binary(native, ENV["R2R_RATCN_ROSTER_BINARY"])
      verify_duplicate_id(root, app, environment)
    end
  end

  def self.verify_duplicate_id(root, app, environment)
    source = File.read(File.join(app, "app.rb")).sub("CrewMember.new('2', 'Grace'", "CrewMember.new('1', 'Grace'")
    File.write(File.join(app, "duplicate.rb"), source)
    native = RatcnPackageChecks.build_native(root, app, environment, "duplicate.rb")
    RatatuiTutorialChecks.with_session(native) do |session|
      message = session.finish
      unless !session.status.success? && message.include?('invalid or duplicate row ID in table "crew": "1"') &&
          session.output.include?("\e[?1006l")
        raise "duplicate row ID did not report an error after cleanup: #{message}"
      end
    end
  end

  def self.row_order(screen)
    screen.lines.filter_map { |line| line[/\b(Ada|Grace|Matz)\b.*\b(Engineer|Captain|Designer)\b/, 1] }
  end

  def self.verify_pty(native)
    RatatuiTutorialChecks.with_session(native) do |app|
      app.await("roster initially shows all crew") { |screen, _| row_order(screen) == %w[Ada Grace Matz] }
      app.key("\e[B\e[B\r")
      app.await("Enter populates Grace's editor by ID") do |screen, _|
        screen.include?("Editing 2: Grace") && screen.lines.any? { |line| line.strip == "Captain" }
      end
      app.key("\e3")
      app.await("hours sort is numeric and preserves Grace") do |screen, _|
        row_order(screen) == %w[Grace Matz Ada] && screen.include?("Editing 2: Grace")
      end
      app.key("\r\t\t\t\e[H\e[3~oops\t\r")
      app.await("non-numeric hours preserves the draft") do |screen, _|
        screen.include?("Hours must be a nonnegative whole number") &&
          screen.lines.any? { |line| line.strip == "oops" } && row_order(screen) == %w[Grace Matz Ada]
      end

      app.key("\e[Z" * 4 + "\e[B\r")
      app.await("dirty draft blocks switching to Matz") do |screen, _|
        screen.include?("Save or revert before switching") &&
          screen.lines.any? { |line| line.strip == "Grace" } && screen.lines.any? { |line| line.strip == "oops" }
      end
      app.key("\t" * 5 + "\r")
      app.await("Revert restores Grace's hours") { |screen, _| screen.include?("Draft reverted") && screen.lines.any? { |line| line.strip == "2" } }

      app.key("\e[Z\e[Z\e[H\e[3~15\t\r")
      app.await("saving the active sort field reorders the same ID") do |screen, _|
        screen.include?("Saved 2: Grace") && row_order(screen) == %w[Matz Ada Grace] &&
          screen.lines.any? { |line| line.match?(/Grace.*Captain.*15/) }
      end
      app.key("\e[Z" * 4 + "s")
      app.await("keyboard sort shortcut reverses the active column") { |screen, _| row_order(screen) == %w[Grace Ada Matz] }
      app.key("\e[A\r")
      app.await("clean draft permits editing a different stable ID") { |screen, _| screen.include?("Editing 1: Ada") }
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    puts "Installed Ratcn roster passed numeric sort, stable editing, validation, draft protection, save/revert and cleanup."
  end
end

RatcnRosterChecks.verify if $PROGRAM_NAME == __FILE__
