require 'json'
require 'open3'
require_relative 'report'

# Keep credentials in the installed CLI. Scope overrides to this process.
module HostedCodex
  module_function

  def arguments(cli, journal, instructions)
    prefix = [RbConfig.ruby, '-EUTF-8']
    tool = File.join(__dir__, 'tool.rb')
    config = {
      'forced_login_method'=>'chatgpt', 'model_provider'=>'openai',
      'developer_instructions'=>instructions,
      'notify'=>[*prefix, __FILE__, 'notify', journal],
      'mcp_servers.rustycanvas.command'=>prefix.first,
      'mcp_servers.rustycanvas.args'=>['-EUTF-8', tool, journal, 'codex'],
      'mcp_servers.rustycanvas.tools.publish.approval_mode'=>'approve',
      'mcp_servers.rustycanvas.tools.inspect_canvas.approval_mode'=>'approve'
    }
    [cli, *config.flat_map { |name,value| ['-c', "#{name}=#{JSON.generate(value)}"] }]
  end

  def start(cli, journal, instructions, home, thread = nil)
    ENV['CODEX_HOME'] = home
    ENV.delete('OPENAI_API_KEY')
    ENV.delete('CODEX_API_KEY')
    message, status = Open3.capture2e(cli, 'login', 'status')
    unless status.success? && message.lines.any? { |line| line.strip == 'Logged in using ChatGPT' }
      abort 'Sign in with ChatGPT using codex login, then open a new Codex tab.'
    end
    argv = arguments(cli, journal, instructions)
    argv.push('resume',thread) if thread
    exec(*argv)
  end

  # The CLI reports the input and final reply together, after any MCP calls.
  def complete(journal, event)
    return unless event['type'] == 'agent-turn-complete'
    messages = event['input-messages']
    return unless messages.is_a?(Array)
    turn, reply = event.values_at('turn-id', 'last-assistant-message')
    prompt = messages.last
    return unless [turn, prompt, reply].all? { |value| value.is_a?(String) && !value.strip.empty? }

    record_turn(journal, turn, prompt, reply, event['thread-id'])
  end

  def record_turn(journal, turn, prompt, reply, thread)
    File.open(journal, 'a+:UTF-8', 0600) do |file|
      file.flock(File::LOCK_EX)
      file.rewind
      return if file.each_line.any? { |line| line.include?('"codex_turn"') && JSON.parse(line)['codex_turn'] == turn }

      now = Time.now.to_f
      input = JSON.generate(type:'prompt', at:now, text:prompt, after_publish:true)
      output = JSON.generate(type:'stop', at:now, text:reply, codex_turn:turn, codex_thread:thread)
      file.write("#{input}\n#{output}\n")
    end
  end
end

if $PROGRAM_NAME == __FILE__
  case ARGV.shift
  when 'notify' then HostedCodex.complete(ARGV.fetch(0), JSON.parse(ARGV.fetch(1)))
  when 'start' then HostedCodex.start(*ARGV)
  end
end
