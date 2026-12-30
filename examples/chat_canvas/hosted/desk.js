'use strict'
const $=id=>document.getElementById(id)
const headers={'X-Workspace':document.currentScript.dataset.token,'Content-Type':'application/json'}
const saved=new Map(), panes=new Map(), folded=new Set()
let model, active, pending=false, sequence=0, mode, groupId, editing
function node(tag,cls,text){
  const el=document.createElement(tag)
  el.className=cls
  if(text)el.textContent=text
  return el
}
function button(text,fn,title=text){
  const b=node('button','',text)
  b.title=title;b.onclick=fn
  return b
}
const provider=t=>({shell:'Shell',pi:'Pi',codex:'Codex'})[t.kind]||'Claude'
const title=t=>t.name||(t.restricted?'Canvas demo':t.goal)||provider(t)+' '+t.address
const groupOf=id=>model.groups.find(g=>g.id===id)
const groupTabs=g=>model.tabs.filter(t=>t.group===g.id)
function status(t){
  if(!t.key||t.status==='Session ended')return ['ended','Ended']
  if(t.reason)return ['attention',t.blocked?'Needs input':'Check session']
  if(t.status==='Status unavailable')return ['','Unknown']
  return t.status==='Ready'?['','Ready']:['working','Working']
}
function sessionButton(t,rail){
  const [tone,label]=status(t)
  const b=button('',()=>select(t),title(t)+' · '+t.path+' · '+t.address)
  b.dataset.id=t.id
  b.classList.toggle('active',t.id===model.selected)
  const name=node('span','cut',title(t))
  name.prepend(node('span','dot '+tone))
  b.append(name)
  if(rail){
    b.classList.add('session')
    b.append(node('small','',label+' · '+provider(t)+(t.questions?' · '+t.questions+' open':'')+' · '+t.address+(t.restricted?' · Restricted':'')))
  }
  return b
}
function select(tab,attention=false){
  folded.delete(tab.group)
  return change({action:'select',id:tab.id,reveal:attention && !tab.blocked && !!tab.questions},attention)
}
function paint(){
  const t=model.tabs.find(tab=>tab.id===model.selected)
  const needs=model.tabs.filter(tab=>tab.reason).sort((a,b)=>Number(b.blocked)-Number(a.blocked))
  $('count').textContent='Needs you · '+needs.length
  const scroll=$('attention').scrollTop
  $('attention').replaceChildren()
  if(!needs.length)$('attention').append(node('small','','Nothing waiting on you'))
  for(const item of needs){
    const b=button('',()=>select(item,true),title(item)+' · '+item.reason)
    b.dataset.id=item.id
    b.append(node('span','cut',title(item)+' · '+item.address),node('small','',item.reason))
    $('attention').append(b)
  }
  $('attention').scrollTop=scroll
  const pending=model.tabs.filter(item=>item.decision && item.status!=='Session ended')
  $('decision-count').textContent='Decisions · '+pending.reduce((n,item)=>n+item.questions,0)
  $('outstanding').replaceChildren(...pending.map(item=>{
    const b=button('',()=>select(item,true),item.decision)
    b.append(node('span','cut',title(item)),node('small','',item.decision))
    return b
  }))
  // Status polling rebuilds the list while someone may be navigating it.
  const focused=$('groups').contains(document.activeElement)?document.activeElement.dataset:null
  $('groups').replaceChildren()
  for(const g of model.groups){
    const group=node('div','group')
    const row=node('div','row'), list=groupTabs(g)
    const choose=button((folded.has(g.id)?'▸ ':'▾ ')+g.name,()=>{
      const target=list.find(item=>item.id===g.last&&item.key)||list.find(item=>item.key)
      if(target&&t?.group!==g.id)return select(target)
      if(folded.has(g.id))folded.delete(g.id);else folded.add(g.id)
      paint()
    },'Switch workspace or fold its tabs · '+g.path)
    choose.className='grow cut'
    choose.dataset.group=g.id
    row.append(choose,button('＋',()=>edit('new',g),'New tab in '+g.name),button('•••',()=>edit('rename',g),'Edit '+g.name))
    group.append(row)
    if(!folded.has(g.id))for(const item of list){
      group.append(closeControl(item,true))
    }
    $('groups').append(group)
  }
  if(focused?.id)$('groups').querySelector('[data-id="'+CSS.escape(focused.id)+'"]')?.focus()
  if(focused?.group)$('groups').querySelector('[data-group="'+CSS.escape(focused.group)+'"]')?.focus()
  const tabs=$('tabs'),offset=tabs.scrollLeft
  tabs.replaceChildren()
  if(t)for(const item of groupTabs(groupOf(t.group)).filter(s=>s.key))tabs.append(closeControl(item,false))
  tabs.scrollLeft=offset
  $('summary').textContent=model.tabs.filter(item=>status(item)[0]!=='ended').length+' live · '+model.groups.length+(model.groups.length===1?' workspace':' workspaces')
  $('add').disabled=!t||!!model.review;$('edit').disabled=!t||!!model.review
  $('add').onclick=()=>edit('new',groupOf(t.group))
  $('edit').onclick=()=>edit('edit',groupOf(t.group),t)
}
function focusPane(t,attention){
  if(!$('fleet').hidden)return
  // Typing in a dialog must not end up in the terminal behind it.
  const dialog=document.querySelector('dialog[open]')
  if(dialog)return dialog.addEventListener('close',()=>focusPane(t,attention),{once:true})
  panes.get(t.id)?.contentWindow.postMessage({type:'activate',decide:!!(attention && !t.blocked && t.questions)},location.origin)
}
function display(attention){
  reviewFrame(model.review)
  for(const id of saved.keys())if(!model.tabs.some(tab=>tab.id===id))saved.delete(id)
  for(const [id,frame] of panes){
    if(!model.mounted.includes(id)){
      const checkpoint=frame.contentWindow.checkpoint?.()
      if(checkpoint&&model.tabs.some(tab=>tab.id===id))saved.set(id,structuredClone(checkpoint))
      frame.remove();panes.delete(id)
    }
    else frame.hidden=!!model.review||id!==model.selected
  }
  const t=model.tabs.find(tab=>tab.id===model.selected)
  $('empty').hidden=!!t||!!model.review
  if(model.review){active=null;return}
  if(!t){
    $('empty').replaceChildren(node('h2','','No open sessions'),button('New workspace',()=>edit('create'),'Choose a project folder and start its first tab.'),button('Review History',()=>openPicker('history'),'Browse closed sessions without restarting them.'))
    active=null
    return
  }
  if(!panes.has(t.id)){
    const frame=node('iframe','')
    frame.preferences=panePreferences()
    frame.kind=t.kind
    frame.title=title(t)
    frame.checkpoint=saved.get(t.id);saved.delete(t.id)
    frame.className='loading'
    frame.onload=()=>{
      frame.className=''
      sendTheme(frame)
      layouts.bind(frame,t.run)
      layouts.sync()
      if(!frame.hidden)focusPane(t,attention)
    }
    frame.src='/pane/'+t.key
    panes.set(t.id,frame)
    $('panes').append(frame)
  }else if(active!==t.id||attention)focusPane(t,attention)
  if(active!==t.id)$('tabs').querySelector('.active')?.scrollIntoView({block:'nearest',inline:'nearest'})
  active=t.id
}
// Each app theme names the terminal theme that goes with it.
function matchingTerminal(theme){
  return [...$('theme').options].find(option=>option.value===theme).dataset.terminal
}
// Terminals get the theme to show. The saved choice stays in the preferences.
function panePreferences(){
  const prefs=model.preferences
  return prefs.terminalTheme==='Default'?{...prefs,terminalTheme:matchingTerminal(prefs.theme)}:prefs
}
function sendPreferences(){
  for(const frame of panes.values()){
    frame.preferences=panePreferences()
    frame.contentWindow.postMessage({type:'preferences',value:frame.preferences},location.origin)
  }
}
// Sent again after a page loads, in case the theme changed on the way.
function sendTheme(frame){
  frame.contentWindow?.postMessage({type:'theme',value:model.preferences.theme},location.origin)
}
async function refresh(payload,attention){
  const serial=++sequence
  const response=await fetch('/desk',{method:payload?'POST':'GET',headers,body:JSON.stringify(payload)})
  if(serial!==sequence)return
  if(!response.ok)throw Error((await response.json()).error||'Workspace request failed')
  const next=await response.json()
  if(serial!==sequence)return
  if(!payload&&JSON.stringify(next)===JSON.stringify(model))return
  if(payload)$('notice').textContent=''
  const changed=JSON.stringify(model?.preferences)!==JSON.stringify(next.preferences)
  model=next
  if(changed){
    $('right').setAttribute('aria-expanded',!model.preferences.rightHidden)
    const root=document.documentElement
    root.dataset.theme=model.preferences.theme
    // The native desk accepts the manual title treatment or a system color scheme.
    window.webkit?.messageHandlers?.appearance?.postMessage(
      ['flight-manual','red-leader-light','flight-apricot','system'].includes(root.dataset.theme)?root.dataset.theme:getComputedStyle(root).colorScheme)
    document.querySelectorAll('iframe').forEach(sendTheme)
    sendPreferences()
  }
  if(payload && ['select','new','create','review','resume'].includes(payload.action))hideFleet()
  paint()
  display(attention)
  updateFleet()
  updateBrowser()
}
// WebKit drops the keyboard focus when a dialog closes. Give it back to the
// field that had it, unless the tab changed or something else took it.
function openDialog(dialog){
  const frame=document.activeElement
  let field=frame
  while(field?.contentDocument?.activeElement)field=field.contentDocument.activeElement
  dialog.addEventListener('close',()=>{
    // The closed dialog can still count as focused here.
    const now=document.activeElement
    if((now!==document.body&&!dialog.contains(now))||!frame.isConnected||frame.hidden)return
    frame.contentWindow?.focus()
    field.focus()
  },{once:true})
  dialog.showModal()
}
let waiting
async function change(payload,attention=false){
  if(pending)return
  pending=true
  // Only the dialog that sent the request closes with it.
  const dialog=[$('editor'),$('settings')].find(dialog=>dialog.open)
  if(payload.action==='close')$('notice').textContent='Closing and saving to History…'
  if(payload.action==='resume')$('notice').textContent='Reopening session…'
  $('save').disabled=true
  try{
    await refresh(payload,attention)
    dialog?.close()
  }catch(e){$(dialog===$('editor')?'problem':'notice').textContent=e.message}
  finally{
    pending=false
    $('save').disabled=false
    const next=waiting
    waiting=null
    if(next)openFromMenu(next)
  }
}
// Starting another session is optional when a live one covers the same work.
let reuseTimer
$('name').oninput=()=>{
  clearTimeout(reuseTimer)
  const q=$('name').value.trim()
  $('reuse').replaceChildren()
  if(!['new','create'].includes(mode)||q.length<3)return
  reuseTimer=setTimeout(async()=>{
    try{
      const res=await fetch('/jump',{method:'POST',headers,body:JSON.stringify({q,scope:'default'})})
      if(!res.ok)return
      const rows=await res.json()
      if(q!==$('name').value.trim()||!$('editor').open||!['new','create'].includes(mode))return
      const recent=rows.find(row=>row.history)
      const suggestions=rows.filter(row=>!row.history).slice(0,recent?2:3)
      if(recent)suggestions.push(recent)
      for(const row of suggestions){
        const b=row.history
          ?button('Review in History · '+row.name+' · '+row.group,()=>change({action:'review',id:row.id}))
          :button('Continue '+row.name+' · '+row.group,()=>jumpExisting(row.id))
        b.type='button';b.className='cut'
        $('reuse').append(b)
      }
    }catch{/* Starting a session remains available offline. */}
  },160)
}
function jumpExisting(id){
  const t=model.tabs.find(t=>t.id===id)
  if(t)select(t,!!t.reason)
}
function edit(action,group,tab){
  $('reuse').replaceChildren()
  mode=action;groupId=group?.id;editing=tab?.id
  $('problem').textContent=''
  $('title').textContent={create:'New workspace',new:'New tab',rename:'Edit workspace',edit:'Edit tab'}[mode]
  $('kindLabel').hidden=!['create','new'].includes(mode)
  $('kind').value='claude'
  $('save').title=['create','new'].includes(mode)?'Start the selected harness in this folder.':'Apply your changes.'
  $('save').textContent=['create','new'].includes(mode)?'Start':'Save'
  $('directory').hidden=mode!=='create'
  $('path').required=mode==='create'
  $('path').value=group?.path||groupOf(model.tabs.find(t=>t.id===model.selected)?.group)?.path||''
  $('destination').hidden=mode!=='edit'
  $('target').replaceChildren(...model.groups.map(g=>new Option(g.name,g.id)))
  $('target').value=groupId||''
  $('name').value=tab?title(tab).slice(0,80):mode==='rename'?group.name:''
  $('name').placeholder=mode==='new'?'e.g. Review tests':''
  $('description').textContent=mode==='edit'?'Moving a tab keeps its current process and folder.':mode==='create'?'Starts a new session in this folder.':group.path
  const removeGroup=mode==='rename'&&!groupTabs(group).length
  $('closeWorkspace').hidden=mode!=='rename'||removeGroup
  $('remove').hidden=!removeGroup
  $('remove').textContent='Remove empty group'
  openDialog($('editor'))
  $('name').select()
}
$('remove').onclick=()=>change({action:'remove',group:groupId,id:editing})
$('cancel').onclick=()=>$('editor').close()
$('form').onsubmit=e=>{
  e.preventDefault()
  const group=mode==='edit'?$('target').value:groupId
  folded.delete(group)
  change({action:mode,group,id:editing,kind:$('kind').value,name:$('name').value.trim(),path:$('path').value.trim()})
}
$('create').onclick=()=>edit('create')
$('right').onclick=()=>{
  if(model.review||model.tabs.find(tab=>tab.id===active)?.kind==='shell'){
    $('notice').textContent=model.review?'Review keeps both panels available.':'Shell tabs have no agent panels.'
    return
  }
  layouts.open('t')
}
$('toggle').onclick=()=>{
  if(currentPage?.layout)return layouts.open('g')
  change({action:'preferences',preferences:{compact:!model.preferences.compact}})
}
// The native window supplies the installed monospaced families. A browser keeps
// the static list. macOS leaves out SF Mono, which the terminal can still use.
const fonts=[...new Set([...(window.monospacedFonts||[...$('family').options].map(o=>o.value)),'SF Mono'])]
  .sort((a,b)=>a.localeCompare(b))
function listFonts(selected){
  // Keep a saved font that is no longer offered instead of silently replacing it.
  const names=fonts.includes(selected)?fonts:[selected,...fonts]
  $('family').replaceChildren(...names.map(name=>new Option(name,name)))
  $('family').value=selected
}
function nameDefaultTerminal(){
  $('terminalTheme').options[0].textContent=`Default (${matchingTerminal($('theme').value)})`
}
$('theme').onchange=nameDefaultTerminal
$('prefs').onclick=()=>{
  const prefs=model.preferences
  listFonts(prefs.font)
  $('point').value=prefs.size
  $('meta').checked=prefs.meta
  $('ligatures').checked=prefs.ligatures
  $('gpu').checked=prefs.gpu
  $('theme').value=prefs.theme
  nameDefaultTerminal()
  $('terminalTheme').value=prefs.terminalTheme
  $('reopen').value=prefs.reopen
  openDialog($('settings'))
}
$('prefCancel').onclick=()=>$('settings').close()
// Switching sessions preserves drafts. An open panel dialog keeps the keyboard.
function stepTab(by){
  if(panes.get(active)?.contentDocument?.querySelector('dialog[open]'))return
  const tab=model.tabs.find(t=>t.id===model.selected)
  if(!tab)return
  const tabs=groupTabs(groupOf(tab.group)).filter(t=>t.key)
  const next=tabs[(tabs.indexOf(tab)+by+tabs.length)%tabs.length]
  if(next&&next!==tab)select(next)
}
// The native menu's commands. A dialog that is already open keeps its text.
function openFromMenu(what){
  if(!model||document.querySelector('dialog[open]'))return
  // The request can change the current tab, so let it finish first.
  if(pending){waiting=what;return}
  if(what==='settings')return $('prefs').click()
  if(what==='workspace')return edit('create')
  // Fleet covers the current tab.
  if(model.review||!$('fleet').hidden)return
  if(what==='edit')return $('edit').click()
  if(what==='next'||what==='previous')return stepTab(what==='next'?1:-1)
  const group=groupOf(model.tabs.find(t=>t.id===model.selected)?.group)
  if(group)edit('new',group)
  else edit('create')
}
$('preferences').onsubmit=e=>{
  e.preventDefault()
  change({action:'preferences',preferences:{font:$('family').value,size:$('point').valueAsNumber,
    meta:$('meta').checked,ligatures:$('ligatures').checked,gpu:$('gpu').checked,theme:$('theme').value,
    terminalTheme:$('terminalTheme').value,reopen:$('reopen').value}})
}
window.addEventListener('message',e=>{
  if(e.origin!==location.origin||e.source!==panes.get(active)?.contentWindow)return
  if(e.data?.type==='split'){
    const {key,value}=e.data
    if(currentPage?.layout)return
    if(['columns','rows'].includes(key))change({action:'preferences',preferences:{[key]:value}})
    return
  }
  if(e.data?.type!=='open-session')return
  const tab=model.tabs.find(t=>t.id===e.data.id&&t.key)
  if(tab)select(tab,true)
})
async function poll(){
  if(!pending)try{await refresh()}catch(e){$('notice').textContent='Workspace unavailable. Reconnecting…'}
  setTimeout(poll,1000)
}
