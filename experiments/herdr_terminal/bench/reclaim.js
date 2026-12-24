// Only served by the isolated fixture. The production app has no such route.
(async()=>{
  const sleep=ms=>new Promise(resolve=>setTimeout(resolve,ms))
  const mark=phase=>fetch('/sample',{method:'POST',headers,body:JSON.stringify({
    phase,mounted:panes.size,live:model?.tabs?.length,archived:model?.historyCount
  })})
  async function until(condition){
    const limit=performance.now()+10000
    while(!condition()){
      if(performance.now()>limit)throw Error('No response from test terminal')
      await sleep(10)
    }
  }
  try{
    await until(()=>model?.tabs.length===80)
    const tabs=model.tabs.slice()
    let seen=0
    for(const tab of tabs){
      if(active!==tab.id)await select(tab)
      await until(()=>panes.get(tab.id)?.contentWindow.probe?.attached())
      const p=panes.get(tab.id).contentWindow.probe
      p.sendText('V')
      await until(()=>{
        const b=p.term.buffer.active
        return b.getLine(b.viewportY)?.translateToString(true).startsWith('V00001')
      })
      if(!p.accelerated())throw Error('lost GPU')
      if(++seen===3){
        await sleep(1200)
        await mark('three')
        await sleep(3000)
        await mark('walk')
      }
    }
    await sleep(1200)
    await mark('eighty')
    await sleep(3000)
    await mark('closing')
    if(model.tabs.length!==80 || model.groups.length!==1)throw Error('unexpected fixture')
    const runs=Object.fromEntries(model.tabs.map(t=>[t.id,t.run]))
    await change({action:'close',group:model.groups[0].id,runs,stop:true})
    await until(()=>model.tabs.length===0&&model.historyCount===80)
    await sleep(2000)
    await mark('empty')
    await sleep(3000)
    await mark('end')
  }catch(e){
    await fetch('/sample',{method:'POST',headers,body:JSON.stringify({phase:'error',message:e.message})})
  }
})()
