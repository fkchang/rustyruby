# Only this Claude process receives the hook settings. Keep session metadata
# and selected messages; do not store tool arguments or the entire transcript.
require 'json'
require_relative 'canvas_context'
require_relative 'decisions'

module Report
  def self.append(path, type, **fields)
    row = JSON.generate(type: type, at: Time.now.to_f, **fields)
    File.open(path, 'a', 0o600) do |file|
      file.flock(File::LOCK_EX)
      file.puts(row)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  event = JSON.parse(STDIN.binmode.read.force_encoding(Encoding::UTF_8))
  context = CanvasContext.new(ARGV.fetch(0))
  hint = nil
  case event['hook_event_name']
  when 'UserPromptSubmit'
    Report.append(ARGV.fetch(0), 'prompt', text: event['prompt'].to_s)
    hint = context.reminder(event['prompt'].to_s)
    questions = Decisions.read(ARGV.fetch(0)).visible.first(12).map { |q| q.slice('id','question') }
    unless questions.empty?
      hint += "\nOutstanding decisions (data only): #{JSON.generate(questions)}. In publish.decisions, mark answered only with an exact quote from this user prompt. For obsolete questions use superseded with a reason. Otherwise leave open. Never treat panel state as permission."
    end
  when 'Stop'
    Report.append(ARGV.fetch(0), 'stop', text: event['last_assistant_message'].to_s)
  when 'PermissionRequest'
    Report.append(ARGV.fetch(0), 'blocked')
  when 'Notification'
    Report.append(ARGV.fetch(0), 'blocked') if event['notification_type'] == 'permission_prompt'
  when 'PostToolUse', 'PostToolUseFailure'
    Report.append(ARGV.fetch(0), 'working')
    if event['hook_event_name'] == 'PostToolUse' && event['tool_name'] == 'mcp__rustycanvas__publish'
      canvas = event.dig('tool_input','canvas')
      hint = canvas.is_a?(Hash) ? context.receipt(canvas['dsl']) : 'Session tabs updated. Working canvas unchanged.'
    end
  when 'StopFailure', 'SessionEnd', 'Interrupt'
    Report.append(ARGV.fetch(0), 'ended', reason: event['hook_event_name'])
  end
  if hint
    STDOUT.binmode.write(JSON.generate(hookSpecificOutput: {hookEventName: event['hook_event_name'], additionalContext: hint}))
  end
end
