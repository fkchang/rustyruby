require "ruby2rust/ratatui/widgets"
require_relative "model"
require_relative "replay"
require_relative "live_tui"

rust_import "ratatui::UI", as: :UI

def run_mass_deploy
  live_mode = ARGV.length == 3 && ARGV.fetch(0) == "--live"
  test_mode = ARGV.length == 1 && ARGV.fetch(0) == "--test"
  replay_mode = ARGV.length == 2 && ARGV.fetch(0) == "--replay"
  abort "Usage: mass-deploy-tui --test | --replay FILE | --live REPO BRIDGE" unless
    test_mode || replay_mode || live_mode
  return run_live(ARGV.fetch(1), ARGV.fetch(2)) if live_mode
  mode = test_mode ? "test" : "replay"
  replay = MassDeployReplay.new(["admin", "billing-engine"], [JSON.parse("{}")])
  replay = read_mass_deploy_replay(ARGV.fetch(1)) if replay_mode

  names = replay.systems
  model = new_mass_deploy_model(names, mode)
  cursor = 1
  origin = 0
  finished = false
  failed = false

  UI.run do |terminal|
    until finished
      now_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
      model = model.tick(now_ms) if mode == "test"
      if mode == "replay" && model.phase == "deploying"
        elapsed_ms = now_ms - origin
        while cursor < replay.entries.length &&
            mass_deploy_event_due?(replay.entries.fetch(cursor), elapsed_ms)
          event = replay.entries.fetch(cursor)
          if event.fetch("type") == "line"
            model = model.record_line(event.fetch("text").to_s, event.fetch("at_ms").to_i)
          else
            model = model.record_exit(event.fetch("status").to_i)
          end
          cursor = cursor + 1
        end
      end

      terminal.draw do |frame|
        area = frame.area
        table_height = model.names.length + 2
        title = mode == "test" ? "mass-deploy-sw | TEST MODE" : "mass-deploy-sw | recorded replay"
        heading = "#{title}\nPhase: #{model.phase}"
        frame.render(UI.paragraph(heading).block(UI.bordered.title("Offline deployment")), area.top(4))

        table = UI.table.column(25).column(15).column(12)
        table = table.add_row(UI.row.cell("System").cell("Status").cell("Duration"))
        index = 0
        while index < model.names.length
          shown = model.elapsed.fetch(index) == "-" ? "-" : "#{model.elapsed.fetch(index)}s"
          table = table.add_row(UI.row.cell(model.names.fetch(index)).cell(model.statuses.fetch(index)).cell(shown))
          index = index + 1
        end
        frame.render_table(table, area.body(4, 0).top(table_height))

        note = ""
        if mode == "test"
          note = "Seed: admin, billing engine, labs deploy\nDeployed elsewhere: labs (deployed separately)"
        end
        if model.phase == "confirming"
          note = "#{note}\nDeploy these systems to PRODUCTION? y/n"
        elsif model.phase == "done"
          note = "#{note}\nAll systems deployed#{mode == "test" ? " (simulated)" : ""}"
        elsif model.phase == "failed"
          note = "#{note}\nDeploy failed (exit status #{model.exit_status})"
        elsif model.phase == "cancelled"
          note = "#{note}\nDeploy cancelled"
        elsif model.phase == "deploying"
          note = "#{note}\nDeploying..."
        end
        frame.render(UI.paragraph(note).yellow, area.body(4 + table_height, 0).top(3))

        log_area = area.body(7 + table_height, 1)
        frame.render(UI.paragraph("").block(UI.bordered.title("Live output (last 12 lines)")), log_area)
        lines = UI.list
        visible = log_area.height - 2
        visible = 0 if visible < 0
        visible = 12 if visible > 12
        model.tail(visible).each { |line| lines = lines.add(line) }
        frame.render_list(lines, log_area.inset(1, 1))
        frame.render(UI.paragraph("q / Ctrl+C to quit").centered, area.bottom(1))
      end

      key = terminal.poll_key(50)
      if key == "q" || key == "ctrl-c"
        finished = true
      elsif model.phase == "confirming" && key == "n"
        model = model.cancel
      elsif model.phase == "confirming" && key == "y"
        origin = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
        model = model.confirm(origin)
      end
    end
    failed = model.phase == "failed"
    UI.fail("Recorded deployment failed") if failed
  end
  0
end

run_mass_deploy
