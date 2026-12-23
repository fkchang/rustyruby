'use strict'
;(()=>{
  function appearance(prefs){
    const font=prefs.font==='SF Mono'?'ui-monospace':'"'+prefs.font+'"'
    return {fontFamily:font+', Menlo, monospace',fontSize:prefs.size,macOptionIsMeta:prefs.meta}
  }
  const term=new Terminal({cursorBlink:false,...appearance(window.frameElement?.preferences||{font:'Menlo',size:13,meta:true}),scrollback:5000,
    theme:{background:'#142426',foreground:'#e9f2f1',cursor:'#a6e1cd'}, allowProposedApi:false})
  const fit=new FitAddon.FitAddon()
  term.loadAddon(fit)
  term.open($('terminal'))
  window.addEventListener('message',event=>{
    if(event.origin!==location.origin||event.source!==parent||event.data?.type!=='preferences')return
    term.options=appearance(event.data.value)
    if($('terminal').clientWidth>50)fit.fit()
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
    term.options.disableStdin=true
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
  // xterm's default maps both Return and Shift-Return to CR. Claude
  // understands the CSI-u encoding for a shifted Return.
  term.attachCustomKeyEventHandler(e=>{
    if(e.key==='Enter'&&e.shiftKey&&!e.ctrlKey&&!e.metaKey&&!e.altKey&&!e.isComposing){
      e.preventDefault()
      if(e.type==='keydown')sendText('\x1b[13;2u')
      return false
    }
    return true
  })
  term.onData(sendText)
  function sendText(text){
    const bytes=new TextEncoder().encode(text)
    for(let i=0;i<bytes.length;i+=16384)push({bytes:btoa(String.fromCharCode(...bytes.subarray(i,i+16384)))})
  }
  term.onResize(({cols,rows})=>push({size:[cols,rows]}))
  new ResizeObserver(()=>{if($('terminal').clientWidth>50)fit.fit()}).observe($('terminal'))
  window.addEventListener('message',event=>{
    if(event.source!==parent||event.origin!==location.origin||event.data?.type!=='activate')return
    requestAnimationFrame(()=>{
      if(window.frameElement?.hidden)return
      fit.fit()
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
      const res=await fetch('/terminal',{headers})
      if(!res.ok)throw Error('terminal read failed')
      const packet=await res.json()
      if(packet.closed)return end('Session ended')
      if(!attached&&packet.attached){
        fit.fit()
        attached=true
        push({size:[term.cols,term.rows]})
        connection.textContent='Herdr · attached'
        if(!window.frameElement?.hidden)term.focus()
      }
      if(packet.bytes){
        const bytes=Uint8Array.from(atob(packet.bytes),c=>c.charCodeAt(0))
        await new Promise(done=>term.write(bytes,done))
      }
    }
  }
  read().catch(()=>end('Stream disconnected'))
})()
