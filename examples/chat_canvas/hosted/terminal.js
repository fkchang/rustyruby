'use strict'
;(()=>{
  function appearance(prefs){
    const font=prefs.font==='SF Mono'?'ui-monospace':'"'+prefs.font+'"'
    const theme=terminalThemes[prefs.terminalTheme]||terminalThemes['Red Leader']
    // Programs often pick colors for a dark terminal. Keep those readable on a
    // light one, and leave dark themes exactly as their authors chose them.
    const light=parseInt(theme.background.slice(1,3),16)>128
    return {fontFamily:font+', Menlo, monospace',fontSize:prefs.size,macOptionIsMeta:prefs.meta,
      theme,minimumContrastRatio:light?4.5:1}
  }
  function frame(prefs){
    $('terminal').parentElement.style.setProperty('--terminal',appearance(prefs).theme.background)
  }
  // xterm draws a run of text as one span, so the font's ligatures apply unless
  // CSS turns them off. Each keeps the width of the characters it replaces.
  function ligatures(prefs){
    $('terminal').style.fontVariantLigatures=prefs?.ligatures===false?'none':'normal'
  }
  ligatures(window.frameElement?.preferences)
  // WebKit draws user-installed fonts in page text but its canvas ignores them.
  // Without OffscreenCanvas, xterm measures cells from page text instead.
  window.OffscreenCanvas=undefined
  const initial=window.frameElement?.preferences||{font:'Menlo',size:13,meta:true}
  frame(initial)
  const term=new Terminal({cursorBlink:false,...appearance(initial),scrollback:5000,allowProposedApi:false})
  const fit=new FitAddon.FitAddon()
  term.loadAddon(fit)
  term.open($('terminal'))
  // A hidden terminal has no page text to measure. Hold new settings until an
  // expanded panel is restored, or xterm keeps the old cell size.
  let waiting=null
  function resize(){
    if($('terminal').clientWidth<=50)return
    if(waiting){
      term.options=appearance(waiting)
      ligatures(waiting)
      frame(waiting)
      waiting=null
    }
    fit.fit()
  }
  window.addEventListener('message',event=>{
    if(event.origin!==location.origin||event.source!==parent||event.data?.type!=='preferences')return
    waiting=event.data.value
    resize()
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
  new ResizeObserver(resize).observe($('terminal'))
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
