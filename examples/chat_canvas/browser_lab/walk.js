(async()=>{
  const timeoutMs=12000, pollMs=40, settleMs=1500, sampleMs=2600
  const sleep=ms=>new Promise(done=>setTimeout(done,ms))
  async function wait(ok){
    const start=performance.now()
    while(!ok()){
      if(performance.now()-start>timeoutMs)throw Error('Timeout '+ok)
      await sleep(pollMs)
    }
  }
  const mark=(phase,error)=>fetch('/sample',{method:'POST',headers,body:JSON.stringify({phase,error})})
  async function settle(label){
    await sleep(settleMs)
    await mark(label)
    await sleep(sampleMs)
    await mark('walk')
  }
  function checkDelayedReceipt(){
    const tab=chosenTab(), page=currentPage
    Object.assign(page,{request:'first',sending:true,notes:[{text:'original'}]})
    tab.browserReceipt={id:'first',status:'unconfirmed'}
    updateBrowser()
    if(page.sending)throw Error('Timed out notes are still locked')
    page.notes[0].text='edited'
    page.notes.push({text:'new'})
    tab.browserReceipt.status='confirmed'
    updateBrowser()
    if(page.notes.map(n=>n.text).join('/')!=='edited/new')throw Error('Late receipt erased drafts')
  }
  try{
    await wait(()=>model?.tabs.length===8&&window.visit)
    await settle('baseline')
    for(const [i,t] of model.tabs.entries()){
      if(active!==t.id)await select(t)
      visit(TEST_ORIGINS[i%2]+'/page/'+i)
      await wait(()=>!currentPage.loading)
      // WebKit suspends scroll reports while the screen is locked.
      if(!document.hidden&&!currentPage.error)await wait(()=>currentPage.position?.length===2||document.hidden)
      if(currentPage.error)throw Error(currentPage.error)
      if([1,2,8].includes(i+1))await settle('visited'+(i+1))
    }
    await select(model.tabs[0])
    await wait(()=>currentPage.url.endsWith('/page/0')&&!currentPage.loading)
    await settle('return')
    checkDelayedReceipt()
    await mark('done')
  }catch(e){await mark('error',String(e)+' - '+document.visibilityState)}
})()
