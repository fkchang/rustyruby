(async()=>{
  const sleep=ms=>new Promise(resolve=>setTimeout(resolve,ms))
  async function until(condition){
    const limit=performance.now()+15000
    while(!condition()){
      if(performance.now()>limit)throw Error('Timeout: '+condition)
      await sleep(35)
    }
  }
  const mark=(phase,other={})=>fetch('/sample',{method:'POST',headers,body:JSON.stringify({phase,frames:panes.size,...other})})
  try{
    await until(()=>model && model.tabs.length>=5)
    async function ready(){
      await until(()=>{
        const doc=panes.get(active)?.contentDocument
        return doc?.querySelector('#connection')?.textContent.includes('attached') && doc.querySelector('iframe')?.dataset.chart==='ready'
      })
    }
    await ready()
    for(const t of model.tabs.slice(1,5)){await select(t);await ready()}
    if(panes.size!==3)throw Error('Pane bound violated')
    await sleep(2200)
    await mark('idle')
    await sleep(8000)
    await mark('active')
    const timings=[]
    $('jump').click()
    await until(()=>found.length===model.tabs.length)
    for(let i=0;i<20;i++){
      const start=performance.now()
      query.value=['cmpgn','chart','campaign 2','team'][i%4]
      await search()
      if(!found.length)throw Error('No jump matches')
      timings.push(performance.now()-start)
      await sleep(Math.max(0,500-(performance.now()-start)))
    }
    picker.close()
    await mark('walk',{timings})
    await sleep(650)
    for(const t of model.tabs.slice(5)){
      await select(t)
      await ready()
      if(panes.size>3)throw Error('Pane bound violated while visiting sessions')
    }
    await sleep(2000)
    await mark('return')
    await sleep(5000)
    await mark('end',{timings})
  }catch(e){await mark('error',{message:e.message})}
})()
