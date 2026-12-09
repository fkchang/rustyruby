class MassDeployModel
  attr_reader :names, :statuses, :started, :durations, :elapsed, :log, :phase, :exit_status, :mode

  def initialize(names, statuses, started, durations, elapsed, log, phase, exit_status, mode)
    @names = names
    @statuses = statuses
    @started = started
    @durations = durations
    @elapsed = elapsed
    @log = log
    @phase = phase
    @exit_status = exit_status
    @mode = mode
  end

  def confirm(now_ms)
    statuses = []
    started = []
    index = 0
    while index < @names.length
      begins = @mode == "test" && (index == 0 || @names.fetch(0) != "admin")
      statuses << (begins ? "deploying" : "pending")
      started << (begins ? now_ms : -1)
      index = index + 1
    end
    MassDeployModel.new(@names, statuses, started, @durations, @elapsed, @log,
      "deploying", @exit_status, @mode)
  end

  def cancel
    MassDeployModel.new(@names, @statuses, @started, @durations, @elapsed,
      @log, "cancelled", @exit_status, @mode)
  end

  def tick(now_ms)
    if @mode != "test" || @phase != "deploying"
      return MassDeployModel.new(@names, @statuses, @started, @durations, @elapsed,
        @log, @phase, @exit_status, @mode)
    end

    statuses = []
    started = []
    elapsed = []
    index = 0
    while index < @names.length
      status = @statuses.fetch(index)
      began = @started.fetch(index)
      duration = @durations.fetch(index)
      shown = @elapsed.fetch(index)
      if status == "deploying" && now_ms >= began + duration
        status = "done"
        shown = format("%.2f", (now_ms - began) / 1000.0)
      end
      statuses << status
      started << began
      elapsed << shown
      index = index + 1
    end

    if @names.length > 0 && @names.fetch(0) == "admin" && statuses.fetch(0) == "done"
      updated_statuses = []
      updated_started = []
      updated_statuses << statuses.fetch(0)
      updated_started << started.fetch(0)
      index = 1
      while index < @names.length
        if statuses.fetch(index) == "pending"
          updated_statuses << "deploying"
          updated_started << now_ms
        else
          updated_statuses << statuses.fetch(index)
          updated_started << started.fetch(index)
        end
        index = index + 1
      end
      statuses = updated_statuses
      started = updated_started
    end

    complete = !statuses.empty?
    statuses.each { |status| complete = false if status != "done" }
    phase = complete ? "done" : "deploying"
    MassDeployModel.new(@names, statuses, started, @durations, elapsed, @log,
      phase, @exit_status, @mode)
  end

  def record_line(line, at_ms)
    statuses = []
    started = []
    elapsed = []
    index = 0
    while index < @names.length
      name = @names.fetch(index)
      status = @statuses.fetch(index)
      began = @started.fetch(index)
      shown = @elapsed.fetch(index)
      if line == "deploying #{name}" && status == "pending"
        status = "deploying"
        began = at_ms
      elsif line.start_with?("#{name} deployed in ") && line.end_with?(" seconds") && status != "failed"
        seconds = line.delete_prefix("#{name} deployed in ").delete_suffix(" seconds")
        parts = seconds.split(".", -1)
        valid = parts.length > 0 && parts.length <= 2
        parts.each do |part|
          valid = false if part.empty?
          part.chars.each { |character| valid = false if character < "0" || character > "9" }
        end
        if valid
          status = "done"
          shown = format("%.2f", seconds.to_f)
        end
      elsif line.start_with?("#{name} FAILED: ")
        status = "failed"
      end
      statuses << status
      started << began
      elapsed << shown
      index = index + 1
    end
    lines = []
    index = @mode == "live" && @log.length > 11 ? @log.length - 11 : 0
    while index < @log.length
      lines << @log.fetch(index)
      index = index + 1
    end
    lines << line
    MassDeployModel.new(@names, statuses, started, @durations, elapsed, lines,
      @phase, @exit_status, @mode)
  end

  def record_exit(status)
    complete = !@statuses.empty?
    @statuses.each { |value| complete = false if value != "done" }
    success = status == 0 && complete
    statuses = []
    @statuses.each do |value|
      statuses << (success || value == "done" ? value : "failed")
    end
    MassDeployModel.new(@names, statuses, @started, @durations, @elapsed, @log,
      success ? "done" : "failed", status, @mode)
  end

  def finish_live(status, interrupted, transport_failed)
    complete = !@statuses.empty?
    @statuses.each { |value| complete = false if value != "done" }
    success = status == 0 && complete && !transport_failed && !interrupted
    statuses = []
    @statuses.each do |value|
      if value == "pending"
        statuses << "not started"
      elsif value == "deploying"
        statuses << "unknown"
      else
        statuses << value
      end
    end
    phase = success ? "done" : (interrupted ? "interrupted" : "failed")
    MassDeployModel.new(@names, statuses, @started, @durations, @elapsed, @log,
      phase, status, @mode)
  end

  def tail(limit)
    lines = []
    index = @log.length > limit ? @log.length - limit : 0
    while index < @log.length
      lines << @log.fetch(index)
      index = index + 1
    end
    lines
  end
end

def new_mass_deploy_model(names, mode)
  statuses = []
  started = []
  durations = []
  elapsed = []
  log = []
  log << ""
  log = log.reject { |line| line.empty? }
  index = 0
  while index < names.length
    statuses << "pending"
    started << -1
    durations << (names.fetch(index) == "admin" ? 2000 : (names.fetch(index) == "billing-engine" ? 3000 : 4000))
    elapsed << "-"
    index = index + 1
  end
  phase = names.empty? ? "nothing_to_deploy" : "confirming"
  MassDeployModel.new(names, statuses, started, durations, elapsed, log, phase, 0, mode)
end
