// Loaded for one Pi process only. The Ruby adapter owns the journal and
// exposes exactly the same MCP tools as it does for Claude.
import {execFileSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'

export default function rustyCanvas(pi) {
  const ruby = process.env.RUSTYCANVAS_RUBY
  const journal = process.env.RUSTYCANVAS_JOURNAL
  if (!ruby || !journal) throw new Error('Launch this extension from RustyCanvas')
  const args = name => ['-EUTF-8', fileURLToPath(new URL(name, import.meta.url)), journal]
  pi.registerMcpServer('rustycanvas', {command:ruby, args:args('tool.rb'), exposure:'direct'})
  function report(hook_event_name, data={}) {
    const output = execFileSync(ruby,args('report.rb'), {
      input:JSON.stringify({hook_event_name,...data}),encoding:'utf8',timeout:5000
    })
    return output ? JSON.parse(output).hookSpecificOutput.additionalContext : ''
  }
  let reply = ''
  pi.on('before_agent_start', event=>{
    reply=''
    const guide=report('UserPromptSubmit',{prompt:event.prompt})
    return {systemPrompt:event.systemPrompt+'\n'+guide}
  })
  pi.on('message_end',({message})=>{
    if(message.role==='assistant')reply=message.content.filter(part=>part.type==='text').map(part=>part.text).join('\n')
  })
  pi.on('ui_prompt_start',()=>{report('PermissionRequest')})
  pi.on('ui_prompt_end',()=>{report('PostToolUse')})
  pi.on('agent_settled',event=>{
    if(event.aborted)report('Interrupt')
    else report('Stop',{last_assistant_message:reply})
  })
}
