'use strict'
;(()=>{
  const panel=element('dialog',null,'gea')
  const open=button('GEA',()=>{panel.showModal();refresh()},'','Review agent sessions and suggested actions.')
  $('status').before(open)
  const header=element('header')
  const reload=button('Refresh',()=>refresh(),'','Check for updated session information.')
  header.append(element('strong','Session review','grow'),reload,button('Close',()=>panel.close(),'','Return to this session.'))
  const body=element('div',null,'scroll')
  panel.append(header,body)
  document.body.append(panel)
  const clock=iso=>new Date(iso).toLocaleString(undefined,{month:'short',day:'numeric',hour:'numeric',minute:'2-digit'})
  function group(label,items,expanded){
    if(!items.length)return
    const section=element('details')
    section.open=expanded
    section.append(element('summary',label+' · '+items.length))
    for(const item of items){
      const row=element('div',null,'entry')
      row.append(element('strong',item.name),element('p',item.reason))
      if(item.task && item.task!==item.name)row.append(element('p',item.task))
      row.append(element('small',[item.project,item.terminal,item.id].filter(Boolean).join('  ·  ')))
      if(item.terminal && parent!==window)row.append(button('Open session',()=>{
        panel.close()
        parent.postMessage({type:'open-session',id:item.id},location.origin)
      },'','Switch to this session.'))
      section.append(row)
    }
    body.append(section)
  }
  function show(data){
    body.replaceChildren()
    if(data.error){
      open.textContent='GEA · ?'
      body.append(element('p',data.error))
      return
    }
    open.textContent=data.fresh?'GEA · '+data.review.length+' to review':'GEA · stale'
    const here=data.current
    body.append(element('h3','This session'))
    if(here){
      body.append(element('strong',here.name),element('p',here.task || here.reason || 'No matching scrum registration.'))
      body.append(element('small',[here.terminal,here.id].filter(Boolean).join(' · ')))
      if(here.terminal){
        const cmd=here.registered?'/handback':'/register'
        const stage=button('Insert '+cmd+' in Claude',()=>{
          panel.close()
          document.dispatchEvent(new CustomEvent('stage-command',{detail:cmd}))
        },'','Insert the command for review without sending it.')
        stage.disabled=state?.status!=='Ready'||disconnected||$('connection').textContent!=='Herdr · attached'
        const line=element('div',null,'row')
        line.append(stage,element('small','Review in the prompt before pressing Return.'))
        body.append(line)
      }
    }else body.append(element('p','No exact match in the current fleet snapshot.'))
    body.append(element('h3',data.count+' live Claude sessions'))
    body.append(element('small','Fleet and scrum checked '+clock(data.checked)+' · GEA census '+clock(data.census)))
    if(!data.fresh)body.append(element('p','Census unavailable or older than two hours. Close suggestions paused.','tag'))
    else body.append(element('p','Review only. Nothing closes automatically.'))
    group('Needs you',data.waiting,true)
    group('Review for closure',data.review,true)
    group('Keep · newer work',data.keep,false)
    if(data.fresh&&!data.review.length)body.append(element('p','No sessions meet both checks.'))
  }
  let loading=false
  async function refresh(){
    if(loading)return
    loading=true
    reload.disabled=true
    reload.textContent='Checking…'
    try{
      const res=await fetch('/gea',{headers:{'X-Workspace':token}})
      if(!res.ok)throw Error()
      show(await res.json())
    }catch{show({error:'Session review unavailable.'})}
    finally{loading=false;reload.disabled=false;reload.textContent='Refresh'}
  }
  refresh()
  setInterval(()=>{if(!document.hidden&&!window.frameElement?.hidden&&!panel.open)refresh()},300000)
})()
