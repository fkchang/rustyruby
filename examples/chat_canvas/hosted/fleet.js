'use strict'
const fleetView={map:true,waiting:false,project:null,id:null,rows:[]}
const fleetRefreshMs=30000
function flight(tab){
  const state=status(tab)[1]
  const project=tab.path?.split('/').pop()||groupOf(tab.group).name
  return {id:tab.id,project,path:tab.path,name:title(tab),host:'Red Leader',provider:provider(tab),
    state:tab.questions?'Decision · '+state:state,alert:!!(tab.reason||tab.questions),
    detail:tab.decision||tab.reason||tab.goal,group:groupOf(tab.group).name}
}
function visitor(item){
  const state=({busy:'Working',idle:'Idle',waiting:'Needs input'})[item.state]||'Unknown'
  return {...item,project:item.path?.split('/').pop()||'Other',provider:'Claude',host:'iTerm',
    state,alert:item.state==='waiting'}
}
function roster(){
  const local=model.tabs.map(flight),ids=new Set(local.map(t=>t.id))
  const visitors=fleetView.rows.filter(t=>!ids.has(t.id)).map(visitor)
  return local.concat(visitors).sort((a,b)=>Number(b.alert)-Number(a.alert)||a.name.localeCompare(b.name))
}
function visibleFlights(all){
  const words=$('locate').value.toLowerCase().trim().split(/\s+/)
  return all.filter(t=>{
    if(fleetView.waiting&&!t.alert)return false
    const field=[t.name,t.project,t.group,t.host,t.provider,t.state,t.detail].join(' ').toLowerCase()
    return words.every(word=>field.includes(word))
  })
}
function chooseFlight(row){
  fleetView.project=row.path
  fleetView.id=row.id
  updateFleet()
}
function flightButton(row){
  const b=button('',()=>chooseFlight(row),row.name+' · '+row.path)
  b.className='flight'
  b.setAttribute('aria-pressed',row.id===fleetView.id)
  b.append(node('strong','',row.name),node('small',row.alert?'alert':'',
    [row.project,row.provider,row.host,row.state].join(' · ')))
  return b
}
function planetButton(rows){
  const row=rows[0], needs=rows.filter(t=>t.alert).length
  const b=button('',()=>chooseFlight(row),row.path)
  b.setAttribute('aria-pressed',row.path===fleetView.project)
  b.append(planetArt(row.path),node('strong','cut',row.project),
    node('small',needs?'alert':'',rows.length+(rows.length===1?' session':' sessions')+
      (needs?' · '+needs+' need you':'')))
  return b
}
function sector(rows){
  const projects=new Map()
  for(const row of rows){
    if(!projects.has(row.path))projects.set(row.path,[])
    projects.get(row.path).push(row)
  }
  return [...projects.values()].sort((a,b)=>a[0].path.localeCompare(b[0].path))
}
function inspectFlight(selected,rows){
  const pane=$('inspector')
  pane.replaceChildren()
  if(!selected)return
  const open=button(selected.external?'Reveal in iTerm ↗':'Open session →',()=>openFlight(selected))
  open.className='launch'
  if(selected.unverified_pane){
    open.disabled=true
    open.textContent='Awaiting fresh iTerm pane map'
  }
  pane.append(node('small','',selected.path),node('h2','',selected.name),
    node('small',selected.alert?'alert':'',[selected.provider,selected.host,selected.state].join(' · ')))
  if(selected.detail)pane.append(node('p','detail',selected.detail))
  pane.append(open)
  if(fleetView.map)pane.append(...rows.filter(t=>t.path===selected.path).map(flightButton))
}
async function openFlight(row){
  const tab=model.tabs.find(t=>t.id===row.id)
  if(tab)return select(tab,!!tab.reason||!!tab.questions)
  if(!row.external||row.unverified_pane)return
  try{
    const res=await fetch('/fleet',{method:'POST',headers,body:JSON.stringify({id:row.id})})
    if(res.ok&&(await res.json()).opened)return
  }catch{}
  $('telemetry').textContent='Could not verify and reveal this iTerm pane. Check that it is still open.'
}
function drawFlights(rows){
  const pane=$('sky'),scroll=pane.scrollTop,detail=$('inspector').scrollTop
  const selected=rows.find(t=>t.id===fleetView.id)||rows[0]
  fleetView.project=selected?.path
  fleetView.id=selected?.id
  pane.classList.toggle('chart',fleetView.map)
  pane.replaceChildren(...(fleetView.map?sector(rows).map(planetButton):rows.map(flightButton)))
  if(!rows.length)pane.append(node('p','','No matching sessions'))
  inspectFlight(selected,rows)
  pane.scrollTop=scroll
  $('inspector').scrollTop=detail
}
function updateFleet(){
  if(!model)return
  const all=roster()
  $('fleetButton').textContent='✧　Fleet · '+all.length
  if($('fleet').hidden)return
  const rows=visibleFlights(all)
  $('manifest').textContent=rows.length+' of '+all.length+' sessions　 /　'+sector(rows).length+
    ' projects　 /　'+all.filter(t=>t.alert).length+' need you'
  $('mapMode').setAttribute('aria-pressed',fleetView.map)
  $('boardMode').setAttribute('aria-pressed',!fleetView.map)
  $('waiting').setAttribute('aria-pressed',fleetView.waiting)
  drawFlights(rows)
}
async function refreshFleet(){
  try{
    const res=await fetch('/fleet',{headers})
    if(!res.ok)throw Error()
    const data=await res.json()
    const stamp=data.checked?'　 /　iTerm snapshot '+new Date(data.checked).toLocaleTimeString():''
    const paneStamp=data.pane_snapshot?' · Last known panes: '+new Date(data.pane_snapshot).toLocaleString():''
    $('telemetry').textContent=data.error||'Red Leader · live'+stamp+paneStamp
    if(JSON.stringify(data.rows)===JSON.stringify(fleetView.rows))return
    fleetView.rows=data.rows
  }catch{
    fleetView.rows=[]
    $('telemetry').textContent='iTerm inventory unavailable'
  }
  updateFleet()
}
function hideFleet(){
  if($('fleet').hidden)return
  $('fleet').hidden=true
  $('fleetButton').setAttribute('aria-expanded',false)
  $('panes').inert=false
  if(active)focusPane({id:active},false)
}
$('fleetButton').onclick=()=>{
  if(!$('fleet').hidden)return hideFleet()
  $('fleet').hidden=false
  $('panes').inert=true
  $('fleetButton').setAttribute('aria-expanded',true)
  updateFleet()
  refreshFleet()
  $('locate').focus()
}
$('leave').onclick=hideFleet
$('mapMode').onclick=()=>{fleetView.map=true;updateFleet()}
$('boardMode').onclick=()=>{fleetView.map=false;updateFleet()}
$('waiting').onclick=()=>{fleetView.waiting=!fleetView.waiting;updateFleet()}
$('locate').oninput=updateFleet
document.addEventListener('keydown',e=>{
  if(e.key==='Escape'&&!document.querySelector('dialog[open]')&&!$('locate').value)hideFleet()
})
refreshFleet()
setInterval(()=>{if(!$('fleet').hidden)refreshFleet()},fleetRefreshMs)
