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
  // WebGL draws one cell at a time, which splits ligatures and joined emoji. Mark
  // those runs so it draws each as one shape. Page text joins ligatures by itself, and
  // marking them there makes it slower.
  const emoji=/\p{RI}{2}|\p{Extended_Pictographic}(?:\p{Emoji_Modifier}|\ufe0f?\u200d\p{Extended_Pictographic}|\ufe0f\u20e3)+(?:\ufe0f?\u200d\p{Extended_Pictographic}\p{Emoji_Modifier}?)*/gu
  const symbols=/[-+*/\\<>=!&|:;.#~?%^$@_]{2,8}|www/g
  const runs=pattern=>text=>Array.from(text.matchAll(pattern),m=>[m.index,m.index+m[0].length])
  let joiner=null, joined=true
  function ligatures(prefs){
    joined=prefs?.ligatures!==false
    $('terminal').style.fontVariantLigatures=joined?'normal':'none'
  }
  // WebKit draws user-installed fonts in page text but its canvas ignores them.
  // Without OffscreenCanvas, xterm measures cells from page text instead.
  window.OffscreenCanvas=undefined
  const initial=window.frameElement?.preferences||{font:'Menlo',size:13,meta:true}
  frame(initial)
  const term=new Terminal({cursorBlink:false,...appearance(initial),scrollback:5000,allowProposedApi:true})
  const fit=new FitAddon.FitAddon()
  term.loadAddon(fit)
  term.open($('terminal'))
  bindPaneNavigation(term)
  if(parent!==window&&window.webkit?.messageHandlers?.preview)term.registerLinkProvider({
    provideLinks(y,done){
      const line=term.buffer.active.getLine(y-1)?.translateToString(true)||''
      const links=[]
      for(const m of line.matchAll(/\b(?:http:\/\/)?(?:localhost|127\.0\.0\.1):\d{1,5}(?:\/[^\s<>"']*)?/gi)){
        const text=m[0].replace(/[),.;]+$/,'')
        links.push({text,range:{start:{x:m.index+1,y},end:{x:m.index+text.length,y}},
          activate:()=>parent.postMessage({type:'local-link',url:text},location.origin)})
      }
      done(links)
    }
  })
  term.registerCharacterJoiner(runs(emoji))
  ligatures(initial)
  // A loaded terminal keeps WebGL while hidden. Starting it again would show page
  // text for a moment, at a different width, each time its tab is selected.
  // If WebGL fails or is turned off in Settings, xterm draws page text.
  let webgl=null, failed=false, gpu=initial.gpu!==false
  function accelerate(on){
    if(on&&!webgl&&!failed){
      const addon=new WebglAddon.WebglAddon()
      // xterm draws common letters ahead of time on a canvas outside the page,
      // where WebKit ignores installed fonts. Put that canvas in the page first.
      addon.onChangeTextureAtlas(()=>queueMicrotask(()=>{
        const canvas=addon._renderer?._charAtlas?._tmpCanvas
        if(!canvas||canvas.parentElement)return
        canvas.style.display='none'
        term.element.append(canvas)
      }))
      addon.onContextLoss(()=>{failed=true;accelerate(false);resize()})
      try{term.loadAddon(addon);webgl=addon}catch{failed=true}
    }else if(!on&&webgl){
      const canvases=[...term.element.querySelectorAll('canvas')]
      webgl.dispose()
      webgl=null
      // The add-on leaves its context for the garbage collector. Free it now.
      for(const canvas of canvases)canvas.getContext('webgl2')?.getExtension('WEBGL_lose_context')?.loseContext()
    }
    if(joined&&webgl&&joiner===null)joiner=term.registerCharacterJoiner(runs(symbols))
    if(!(joined&&webgl)&&joiner!==null){term.deregisterCharacterJoiner(joiner);joiner=null}
    // WebGL rounds a cell down to whole pixels. Add one back when that is nearer.
    const width=(term.element.querySelector('.xterm-char-measure-element')?.offsetWidth||0)/32*devicePixelRatio
    term.options.letterSpacing=webgl&&width%1>=.5?1:0
  }
  // A hidden terminal has no page text to measure. Hold new settings until an
  // expanded panel is restored, or xterm keeps the old cell size.
  let waiting=null
  function resize(){
    if($('terminal').clientWidth<=50)return
    if(waiting){
      term.options=appearance(waiting)
      ligatures(waiting)
      frame(waiting)
      gpu=waiting.gpu!==false
      if(!gpu)failed=false
      waiting=null
    }
    accelerate(gpu)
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
  // In a program that takes the wheel, xterm keeps 30% of a trackpad's movement
  // and sends one step per event at most. Send a step for every line instead.
  let moved=0, steps=null
  term.attachCustomWheelEventHandler(e=>{
    const taken=term.modes.mouseTrackingMode!=='none'||term.buffer.active.type==='alternate'
    if(!taken||e.deltaMode!==WheelEvent.DOM_DELTA_PIXEL||e.shiftKey)return true
    e.preventDefault()
    if(moved*e.deltaY<0)moved=0
    moved+=e.deltaY/(term.element.querySelector('.xterm-screen').clientHeight/term.rows)
    const lines=Math.trunc(moved)
    moved-=lines
    // xterm still picks the position and encoding. One request carries every step.
    steps=''
    const {clientX,clientY,ctrlKey,altKey,metaKey}=e
    for(let i=0;i<Math.abs(lines);i++)e.target.dispatchEvent(new WheelEvent('wheel',{deltaY:Math.sign(lines),
      deltaMode:WheelEvent.DOM_DELTA_LINE,bubbles:true,cancelable:true,clientX,clientY,ctrlKey,altKey,metaKey}))
    const text=steps
    steps=null
    if(text)sendText(text)
    return false
  })
  term.onData(text=>{if(steps===null)sendText(text);else steps+=text})
  function sendText(text){
    const bytes=new TextEncoder().encode(text)
    for(let i=0;i<bytes.length;i+=16384)push({bytes:btoa(String.fromCharCode(...bytes.subarray(i,i+16384)))})
  }
  let resized=0
  term.onResize(({cols,rows})=>{
    resized=performance.now()
    push({size:[cols,rows]})
  })
  new ResizeObserver(resize).observe($('terminal'))
  // WebKit keeps few WebGL drawings alive at once. Let go when the tab is unloaded.
  window.addEventListener('pagehide',()=>accelerate(false))
  window.addEventListener('message',event=>{
    if(event.source!==parent||event.origin!==location.origin||event.data?.type!=='activate')return
    requestAnimationFrame(()=>{
      if(window.frameElement?.hidden)return
      resize()
      if(event.data.decide)document.querySelector('#detail input:checked')?.focus()
      else if(window.restorePaneFocus)window.restorePaneFocus()
      else term.focus()
    })
  })
  // Herdr sends the history broken into lines of the width it is given, and xterm
  // cannot join them again. Attach at the size on screen, and once more when the
  // terminal has become wider than that. Typing waits until it is done.
  let width=0, replay=false, resume=null, place=null
  // Herdr may hold less history than xterm, so only ask again if a line was cut.
  function cut(){
    const rows=term.buffer.normal
    const used=(row,at)=>{const cell=row.getCell(at);return cell.getChars()!==''||cell.getWidth()===0}
    for(let i=0;i<rows.length;i++){
      const row=rows.getLine(i)
      if(used(row,width-1)&&!used(row,width))return true
    }
    width=term.cols
    return false
  }
  // Rows move when the width changes but the text does not. Keep a scrolled view
  // in place by the amount of text from its top row to the end.
  const size=i=>term.buffer.normal.getLine(i).translateToString(true).length
  function mark(){
    const rows=term.buffer.active
    if(rows.type!=='normal'||rows.viewportY>=rows.baseY)return null
    let text=0
    for(let i=rows.viewportY;i<rows.length;i++)text+=size(i)
    return {text,until:performance.now()+500}
  }
  function restore(){
    let i=term.buffer.normal.length, text=0
    while(i>0&&text<place.text)text+=size(--i)
    term.scrollToLine(i)
  }
  async function attach(){
    const sent=queue, held=new Promise(done=>resume=done)
    queue=sent.then(()=>held)
    await sent
    resize()
    width=term.cols
    place=mark()
    const res=await fetch('/terminal',{method:'POST',headers,body:JSON.stringify({attach:[term.cols,term.rows]})})
    if(!res.ok)throw Error('terminal attach failed')
    replay=true
  }
  async function read(){
    while(!stopped){
      if(window.frameElement?.hidden){
        await new Promise(resolve=>setTimeout(resolve,300))
        continue
      }
      if(!resume&&(!width||(term.cols>width&&performance.now()-resized>250&&cut())))await attach()
      const res=await fetch('/terminal',{headers})
      if(!res.ok)throw Error('terminal read failed')
      const packet=await res.json()
      if(packet.closed)return end('Session ended')
      if(resume&&packet.attached){
        resume()
        resume=null
      }
      if(!attached&&packet.attached){
        resize()
        attached=true
        push({size:[term.cols,term.rows]})
        connection.textContent='Herdr · attached'
        if(!window.restorePaneFocus&&!window.frameElement?.hidden&&!parent.document.querySelector('dialog[open]'))term.focus()
      }
      if(packet.bytes){
        // The replay clears the screen but not the older lines above it.
        if(replay)term.write('\x18\x1b[?1049l\x1b[3J')
        replay=false
        const bytes=Uint8Array.from(atob(packet.bytes),c=>c.charCodeAt(0))
        await new Promise(done=>term.write(bytes,done))
        // The replay takes several reads.
        if(place&&performance.now()>place.until)place=null
        if(place)restore()
      }
    }
  }
  read().catch(()=>end('Stream disconnected'))
})()
