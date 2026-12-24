(async()=>{
  const sleep=ms=>new Promise(r=>setTimeout(r,ms))
  const now=()=>performance.now()
  const mark=(phase,data={})=>fetch('/sample',{method:'POST',headers,body:JSON.stringify({phase,...data})})
  async function wait(fn,limit=15000){
    const start=now()
    while(!fn()){if(now()-start>limit)throw Error('Timeout '+fn);await sleep(8)}
  }
  function topLine(term){
    const b=term.buffer.active
    return b.getLine(b.viewportY)?.translateToString(true).slice(0,6)
  }
  try{
    await wait(()=>typeof model!=='undefined' && model?.tabs.length)
    const visits=[]
    let api
    for(const tab of model.tabs){
      const start=now()
      if(tab.id!==active)await select(tab)
      await wait(()=>panes.get(tab.id)?.contentWindow.probe?.attached())
      api=panes.get(tab.id).contentWindow.probe
      await wait(()=>api.term.cols===80 && api.term.rows===32)
      api.sendText('V')
      await wait(()=>topLine(api.term)==='V00001')
      if(api.accelerated()!==EXPECT_GPU)throw Error('WebGL not active: '+tab.address)
      visits.push(now()-start)
    }
    const {term,sendText}=api
    let line='',frames=0,stamp=0
    term.onRender(()=>{
      const next=topLine(term)
      if(next!==line){line=next;frames++;stamp=now()}
    })
    async function command(c,goal){
      const start=now()
      sendText(c)
      await wait(()=>line===goal,c==='B'?100000:15000)
      return stamp-start
    }
    await sleep(600)
    await mark('idle',{visits,mounted:panes.size,cols:term.cols,rows:term.rows})
    await sleep(2000)
    await mark('spinner')
    await command('S','S00024')
    await mark('redraw')
    frames=0
    const redraw=await command('F','F00120')
    await mark('fill',{fps:frames*1000/redraw})
    await command('H','H00001')
    await sleep(600)
    await mark('history')
    await sleep(1000)
    await mark('scroll')
    frames=0
    const start=now()
    for(let i=1;i<=120;i++){
      await sleep(Math.max(0,start+1000*i/60-now()))
      term.scrollLines(-3)
    }
    await wait(()=>term.buffer.active.baseY-term.buffer.active.viewportY===360 && line===topLine(term))
    await mark('keys',{fps:frames*1000/(now()-start)})
    term.scrollToBottom()
    await sleep(120)
    const keys=[]
    for(let i=1;i<=20;i++){
      keys.push(await command('K','K'+String(i).padStart(5,'0')))
      await sleep(19)
    }
    await mark('bulk',{keys})
    const ms=await command('B','B00001')
    await mark('end',{mbps:4096/ms,gpu:api.accelerated()})
  }catch(e){await mark('error',{message:e.message,stack:e.stack})}
})()
