require "ruby2rust/process_stream"
require_relative "live_discovery"

def run_live(repo, bridge_path)
  max_events_per_frame = 64
  poll_interval_ms = 50
  interrupt_timeout_ms = 2000
  minimum_confirm_width = 80
  confirm_extra_rows = 18
  names = [""]
  names = names.reject { |name| name.empty? }
  model = new_mass_deploy_model(names, "live")
  discovery = failed_live_discovery("Candidate discovery has not completed")
  discovery_lines = [""]
  discovery_lines = discovery_lines.reject { |line| line.empty? }
  phase = "fetching"
  failure_reason = ""
  transport_failed = false
  runner_active = false
  runner_started = false
  confirmation_ready = false
  selection_visible = false
  interrupted = false
  interrupted_at = 0
  finished = false

  UI.run_stderr do |terminal|
    discovery_command = ProcessStream.command("ruby").arg(bridge_path).arg("discover").arg(repo)
      .unset_env("BUNDLE_GEMFILE").unset_env("RUBYOPT")
    process = discovery_command.start
    until finished
      now_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
      if phase == "fetching" || runner_active
        count = 0
        draining = true
        while draining && count < max_events_per_frame
          event = process.poll
          if event.kind == "pending"
            draining = false
          elsif event.kind == "line"
            if phase == "fetching"
              discovery_lines << event.text if discovery_lines.length < 10
            else
              model = model.record_line(event.text, now_ms)
            end
          elsif event.kind == "read_error" || event.kind == "cleanup_error" || event.kind == "process_error"
            transport_failed = true
            failure_reason = "Process stream error: #{event.text}"
            model = model.record_line("[process stream] #{event.text}", now_ms) if runner_active
          elsif event.kind == "exit" || event.kind == "signal" || event.kind == "spawn_error"
            if phase == "fetching"
              process.close
              if event.kind == "exit" && event.exit_code == 0 && !transport_failed
                discovery = parse_live_discovery(discovery_lines)
                if discovery.error.empty?
                  model = new_mass_deploy_model(discovery.systems, "live")
                  phase = model.phase
                else
                  phase = "failed"
                  failure_reason = discovery.error
                end
              else
                phase = "failed"
                failure_reason = "Candidate discovery failed (#{event.kind}, status #{event.exit_code})" if failure_reason.empty?
              end
            else
              status = event.kind == "exit" ? event.exit_code : -1
              model = model.finish_live(status, interrupted, transport_failed || event.kind != "exit")
              phase = model.phase
              runner_active = false
              failure_reason = "Runner ended (#{event.kind}, status #{status})" if phase == "failed" && failure_reason.empty?
              process.close
            end
            draining = false
          end
          count = count + 1
        end
      end

      if runner_active && interrupted && now_ms - interrupted_at > interrupt_timeout_ms
        process.close
        model = model.finish_live(-1, true, true)
        phase = "interrupted"
        runner_active = false
        failure_reason = "Interrupt cleanup timed out; external operations may continue"
      end

      terminal.draw do |frame|
        area = frame.area
        table_height = model.names.length + 2
        selection_visible = area.width >= minimum_confirm_width && area.height >= table_height + confirm_extra_rows
        if phase == "confirming" && !selection_visible
          frame.render(UI.paragraph("Resize terminal to review the full selection before confirming")
            .yellow.block(UI.bordered.title("mass-deploy-sw | LIVE")), area)
        else
          frame.render(UI.paragraph("mass-deploy-sw | LIVE\nPhase: #{phase}")
            .block(UI.bordered.title("Deployment")), area.top(4))

          if phase != "fetching"
            table = UI.table.column(25).column(15).column(12)
            table = table.add_row(UI.row.cell("System").cell("Status").cell("Duration"))
            index = 0
            while index < model.names.length
              shown = model.elapsed.fetch(index) == "-" ? "-" : "#{model.elapsed.fetch(index)}s"
              table = table.add_row(UI.row.cell(model.names.fetch(index)).cell(model.statuses.fetch(index)).cell(shown))
              index = index + 1
            end
            frame.render_table(table, area.body(4, 0).top(table_height))
          end

          note = ""
          if phase == "fetching"
            note = "Discovering deploy candidates..."
          elsif phase == "confirming"
            note = "Deploy title: #{discovery.title}\n#{discovery.elsewhere_note}\n#{discovery.unrecognized_note}"
          elsif phase == "nothing_to_deploy"
            note = "Deploy title: #{discovery.title}\n#{discovery.elsewhere_note}\n#{discovery.unrecognized_note}\nNothing to deploy"
          elsif phase == "deploying" || phase == "interrupting"
            note = "Running original deployment command..."
          elsif phase == "done"
            note = "All selected systems deployed"
          elsif phase == "cancelled"
            note = "Deploy cancelled before launch"
          elsif phase == "interrupted"
            note = "Interrupted: #{failure_reason}"
          elsif phase == "failed"
            note = "Failed: #{failure_reason}"
          end
          if phase == "confirming"
            frame.render(UI.paragraph(note).yellow.wrapped, area.body(4 + table_height, 2))
            frame.render(UI.paragraph("Deploy these systems to PRODUCTION? y/n").yellow,
              area.bottom(2).top(1))
          else
            frame.render(UI.paragraph(note).yellow.wrapped, area.body(4 + table_height, 0).top(5))
          end

          if runner_started
            log_area = area.body(9 + table_height, 1)
            frame.render(UI.paragraph("").block(UI.bordered.title("Live output (last 12 lines)")), log_area)
            lines = UI.list
            visible = log_area.height - 2
            visible = 0 if visible < 0
            visible = 12 if visible > 12
            model.tail(visible).each { |line| lines = lines.add(line) }
            frame.render_list(lines, log_area.inset(1, 1))
          end
          hint = runner_active ? "q disabled during live run; Ctrl+C interrupts (not rollback)" : "q / Ctrl+C to quit"
          frame.render(UI.paragraph(hint).centered, area.bottom(1))
        end
      end

      key = terminal.poll_key(poll_interval_ms)
      if key == "q"
        if !runner_active
          if phase == "fetching"
            process.cancel
            process.close
          end
          finished = true
        end
      elsif key == "ctrl-c"
        if runner_active
          interrupted = true
          interrupted_at = now_ms
          failure_reason = "Operator interrupted the runner; external operations may continue"
          process.cancel
          phase = "interrupting"
        else
          if phase == "fetching"
            process.cancel
            process.close
          end
          finished = true
        end
      elsif phase == "confirming"
        if key == "n"
          model = model.cancel
          phase = "cancelled"
        elsif !selection_visible
          confirmation_ready = false
        elsif key == "tick"
          confirmation_ready = true
        elsif key == "y" && confirmation_ready
          runner_command = ProcessStream.command("ruby").arg(bridge_path).arg("run").arg(repo)
            .arg(discovery.cms_skipped ? "true" : "false").arg(discovery.spoken_note)
            .unset_env("BUNDLE_GEMFILE").unset_env("RUBYOPT")
          model.names.each { |name| runner_command = runner_command.arg(name) }
          process = runner_command.start
          runner_active = true
          runner_started = true
          model = model.confirm(now_ms)
          phase = "deploying"
        end
      end
    end
    UI.fail("Live deployment did not complete successfully") if phase == "failed" || phase == "interrupted"
  end
  0
end
