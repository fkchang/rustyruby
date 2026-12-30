'use strict'
const panels=(()=>{
  const byId=id=>document.getElementById(id)
  const prefs=()=>window.frameElement?.preferences
  const collapsed={session:false,canvas:false,...window.frameElement?.checkpoint?.collapsed}
  let expanded=null, layout=null, rightHidden
  function splits(){
    const {columns,rows}=prefs()||{}
    if(columns)document.querySelector('main').style.gridTemplateColumns='clamp(300px,'+columns+'%,calc(100% - 420px)) 7px 1fr'
    if(rows)document.querySelector('aside').style.gridTemplateRows='clamp(130px,'+rows+'%,calc(100% - 180px)) 7px 1fr'
  }
  function paint(){
    if(!layout&&rightHidden===undefined)splits()
    for(const id of ['session','canvas']){
      const hidden=!!expanded && expanded!==id
      const folded=!expanded && collapsed[id]
      byId(id).classList.toggle('folded',folded)
      document.body.classList.toggle('fold-'+id,folded)
      byId(id).hidden=hidden
      const toggle=byId('toggle-'+id)
      toggle.setAttribute('aria-expanded',!folded)
      const name=id==='session'?'Session Tabs':'the working canvas'
      toggle.title=(folded?'Open ':'Collapse ')+name
      const expand=byId(id==='session'?'expand-session':'expand')
      expand.textContent=expanded===id?'Restore':'Expand'
      expand.title=expanded===id?'Restore the previous panel layout.':'Give '+name+' the full view.'
    }
    const chatOnly=rightHidden??(layout?layout==='c':!!prefs()?.rightHidden)
    document.body.classList.toggle('wide',!chatOnly&&(!!expanded||layout==='l'))
    document.body.classList.toggle('only-chat',window.frameElement?.kind==='shell'||chatOnly)
    document.body.classList.toggle('one-panel',byId('session').hidden||byId('canvas').hidden)
  }
  function show(id){
    collapsed[id]=false
    if(expanded!==id)expanded=null
    paint()
  }
  function hide(id){
    collapsed[id]=true
    expanded=null
    paint()
  }
  for(const id of ['session','canvas']){
    byId('toggle-'+id).onclick=()=>collapsed[id]?show(id):hide(id)
    byId(id==='session'?'expand-session':'expand').onclick=()=>{
      if(window.frameElement?.chooseLayout){
        window.frameElement.chooseLayout(expanded===id?'r':id==='session'?'s':'w')
        return
      }
      expanded=expanded===id?null:id
      paint()
    }
  }
  function update(old,next){
    const policy=prefs()?.reopen||'important'
    if(!old||policy==='manual')return
    const newCanvas=next.artifacts.length>old.artifacts.length
    const question=next.questions.some(q=>!old.questions.some(prev=>prev.id===q.id&&!prev.snoozed))
    const changed=next.trail.length>old.trail.length||next.decided.length>old.decided.length
    if(newCanvas)collapsed.canvas=false
    if(question||(policy==='any'&&changed))collapsed.session=false
    // A deliberate full-screen view stays put until the reader restores it.
    paint()
  }
  window.addEventListener('message',event=>{
    if(event.origin!==location.origin||event.source!==parent||event.data?.type!=='preferences')return
    if(!layout&&event.data.value.rightHidden)expanded=null
    paint()
  })
  window.addEventListener('keydown',event=>{
    if(!layout&&event.key==='Escape'&&expanded&&!document.querySelector('dialog[open]')){
      event.preventDefault()
      expanded=null
      paint()
    }
  })
  // The hosting desk owns one return point for the entire run, including
  // browser transitions. Temporary layouts never write split preferences.
  const main=document.querySelector('main'), aside=document.querySelector('aside')
  if(window.frameElement)window.frameElement.panelLayout={
    snapshot:()=>({collapsed:{...collapsed},expanded,columns:main.style.gridTemplateColumns,rows:aside.style.gridTemplateRows}),
    setRightHidden(hidden){
      rightHidden=hidden
      paint()
    },
    apply(key,before){
      rightHidden=undefined
      layout=key
      expanded=key==='s'?'session':key==='w'?'canvas':null
      Object.assign(collapsed,{session:false,canvas:false})
      if(!key){
        expanded=before.expanded
        Object.assign(collapsed,before.collapsed)
      }
      paint()
      main.style.gridTemplateColumns=before.columns
      aside.style.gridTemplateRows=before.rows
    }
  }
  paint()
  return {collapsed,show,update}
})()
