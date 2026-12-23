'use strict'
;(()=>{
  function appearance(prefs){
    const theme=terminalThemes[prefs.terminalTheme]||terminalThemes['Red Leader']
    // Programs often pick colors for a dark terminal. Keep those readable on a
    // light one, and leave dark themes exactly as their authors chose them.
    const light=parseInt(theme.background.slice(1,3),16)>128
    $('terminal').parentElement.style.setProperty('--terminal',theme.background)
    return {font:prefs.font,size:prefs.size,optionIsMeta:prefs.meta,ligatures:prefs.ligatures!==false,theme,contrast:light?4.5:1}
  }
  const initial=window.frameElement?.preferences||{font:'Menlo',size:13,meta:true}
  const term=new NativeTerminal($('terminal'),appearance(initial),{
    input:bytes=>{for(let i=0;i<bytes.length;i+=20000)push({bytes:bytes.slice(i,i+20000)})},
    resized:(cols,rows)=>push({size:[cols,rows]})
  })
  window.addEventListener('message',event=>{
    if(event.origin!==location.origin||event.source!==parent||event.data?.type!=='preferences')return
    term.change(appearance(event.data.value))
  })
  const connection=element('small','Attaching…')
  connection.id='connection'
  $('provider').after(connection)
  let attached=false, stopped=false, queue=Promise.resolve()
  const headers={'X-Workspace':token,'Content-Type':'application/json'}
  function end(message){
    stopped=true
    connection.textContent=message
    $('error').textContent='Terminal disconnected. Close and reopen the workspace to reconnect.'
    term.change({disabled:true})
  }
  function push(payload){
    if(!attached||stopped)return
    queue=queue.then(async()=>{
      if(stopped)return
      const res=await fetch('/terminal',{method:'POST',headers,body:JSON.stringify(payload)})
      if(!res.ok)throw Error('terminal write failed')
    }).catch(()=>end('Input disconnected'))
  }
  // Only stage a local slash command. The user supplies the task and presses
  // Return in Claude, with its normal permissions and registration workflow.
  document.addEventListener('stage-command',event=>{
    if(!attached||stopped||!['/register','/handback'].includes(event.detail))return
    term.focus()
    term.paste(event.detail+' ')
  })
  window.addEventListener('message',event=>{
    if(event.source!==parent||event.origin!==location.origin||event.data?.type!=='activate')return
    requestAnimationFrame(()=>{
      if(window.frameElement?.hidden)return
      if(event.data.decide)document.querySelector('#detail input:checked')?.focus()
      else term.focus()
    })
  })
  async function read(){
    while(!stopped){
      if(window.frameElement?.hidden){
        await new Promise(resolve=>setTimeout(resolve,300))
        continue
      }
      // The first request attaches, so it has to know how big the screen is.
      if(!attached)await term.place()
      const res=await fetch(`/terminal?cols=${term.cols}&rows=${term.rows}`,{headers})
      if(!res.ok)throw Error('terminal read failed')
      const packet=await res.json()
      if(packet.closed)return end('Session ended')
      if(!attached&&packet.attached){
        attached=true
        push({size:[term.cols,term.rows]})
        connection.textContent='Herdr · attached'
        if(!window.frameElement?.hidden)term.focus()
      }
      if(packet.bytes)await term.write(packet.bytes)
    }
  }
  read().catch(()=>end('Stream disconnected'))
})()
