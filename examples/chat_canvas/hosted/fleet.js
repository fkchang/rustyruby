'use strict'
const fleetView={map:true,waiting:false,project:null,id:null,rows:[],atlasDetail:false}
const fleetRefreshMs=30000
function flight(tab){
  const state=status(tab)[1]
  const project=tab.path?.split('/').pop()||groupOf(tab.group).name
  return {id:tab.id,project,path:tab.path,name:title(tab),host:'Red Leader',provider:provider(tab),
    state,decision:!!tab.questions,alert:!!(tab.reason||tab.questions),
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
    const field=[t.name,t.project,t.group,t.host,t.provider,t.state,t.decision?'Decision':'',t.detail].join(' ').toLowerCase()
    return words.every(word=>field.includes(word))
  })
}
function chooseFlight(row){
  fleetView.atlasDetail=true
  fleetView.project=row.path
  fleetView.id=row.id
  updateFleet()
}
function flightButton(row){
  const b=button('',()=>chooseFlight(row),row.name+' · '+row.path)
  b.className='flight'
  b.setAttribute('aria-pressed',row.id===fleetView.id)
  b.append(node('strong','',row.name),node('small',row.alert?'alert':'',
    [row.project,row.provider,row.host,row.decision?'Decision · '+row.state:row.state].join(' · ')))
  return b
}
function flightBoard(rows){
  const table=node('table','dispatch-board')
  table.setAttribute('aria-label','Fleet sessions')
  const header=table.createTHead().insertRow()
  for(const label of ['Session','Project','Provider','Host','Activity','Needs you']){
    const th=node('th','',label)
    th.scope='col'
    header.append(th)
  }
  const body=table.createTBody()
  for(const row of rows){
    const tr=body.insertRow()
    const selected=row.id===fleetView.id
    tr.classList.toggle('selected',selected)
    const pick=button(row.name,()=>chooseFlight(row),row.name+' · '+row.project)
    pick.setAttribute('aria-pressed',selected)
    tr.insertCell().append(pick)
    for(const value of [row.project,row.provider,row.host,row.state])tr.insertCell().textContent=value
    const attention=tr.insertCell()
    if(row.alert)attention.append(node('span','request',row.decision?'Decision':'Input'))
    else attention.textContent='—'
    tr.onclick=e=>{if(!pick.contains(e.target))pick.click()}
  }
  return table
}
function planetButton(rows){
  const row=rows[0], needs=rows.filter(t=>t.alert).length
  const b=button('',()=>chooseFlight(row),row.path)
  b.setAttribute('aria-pressed',row.path===fleetView.project)
  b.style.setProperty('--world-size', Math.min(128, 48 + Math.round(18 * Math.sqrt(rows.length)))+'px')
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
// A chart plate has fixed anchors. Filtering hides planets in place.
const chartAnchors=[
  [48,48], [19,32], [80,39], [23,68], [66,70],
  [10,12], [33,14], [56,12], [81,14], [39,30],
  [66,31], [11,50], [86,60], [10,87], [39,85], [62,90], [85,84]
]
function sectorAtlas(rows,all){
  const groups=sector(all).sort((a,b)=>b.length-a.length||a[0].path.localeCompare(b[0].path))
  const visible=new Map(sector(rows).map(group=>[group[0].path,group]))
  const chart=node('div','sector-atlas')
  const plates=Math.ceil(groups.length/chartAnchors.length)
  chart.style.setProperty('--plates',plates)
  groups.forEach((group,index)=>{
    const matches=visible.get(group[0].path)
    if(!matches)return
    const b=planetButton(matches)
    const [x,y]=chartAnchors[index%chartAnchors.length]
    const plate=Math.floor(index/chartAnchors.length)
    b.style.left=x+'%'
    b.style.top=(100*plate+y)/plates+'%'
    b.style.setProperty('--world-size',Math.min(148,30+group.length*7)+'px')
    b.setAttribute('aria-pressed',fleetView.atlasDetail&&group[0].path===fleetView.project)
    chart.append(b)
  })
  return chart
}
function inspectFlight(selected,rows){
  const pane=$('inspector')
  pane.replaceChildren()
  if(!selected)return
  if(fleetView.map&&['flight-manual','red-leader-light','flight-apricot','empire'].includes(document.documentElement.dataset.theme)){
    const close=button('Back to chart',()=>{fleetView.atlasDetail=false;updateFleet();$('sky').querySelector('button')?.focus()})
    pane.append(close)
  }
  const open=button(selected.external?'Reveal in iTerm ↗':'Open session →',()=>openFlight(selected))
  open.className='launch'
  if(selected.unverified_pane){
    open.disabled=true
    open.textContent='Awaiting fresh iTerm pane map'
  }
  const project=node('small','project-name',selected.project)
  project.title=selected.path
  pane.append(project,node('h2','',selected.name),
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
function drawFlights(rows,all){
  const pane=$('sky'),scroll=pane.scrollTop,detail=$('inspector').scrollTop
  const selected=rows.find(t=>t.id===fleetView.id)||rows[0]
  fleetView.project=selected?.path
  fleetView.id=selected?.id
  pane.classList.toggle('chart',fleetView.map)
  const atlas=fleetView.map&&['flight-manual','red-leader-light','flight-apricot','empire'].includes(document.documentElement.dataset.theme)
  $('flightGrid').classList.toggle('atlas-wide',atlas&&(!fleetView.atlasDetail||!rows.length))
  pane.classList.toggle('atlas-sky',atlas)
  const board=!fleetView.map&&['flight-manual','red-leader-light','flight-apricot','empire'].includes(document.documentElement.dataset.theme)
  pane.classList.toggle('board-sky',board)
  if(board&&rows.length)pane.replaceChildren(flightBoard(rows))
  else if(atlas&&rows.length)pane.replaceChildren(sectorAtlas(rows,all))
  else pane.replaceChildren(...(fleetView.map?sector(rows).map(planetButton):rows.map(flightButton)))
  if(!rows.length)pane.append(node('p','','No matching sessions'))
  inspectFlight(selected,rows)
  pane.scrollTop=scroll
  $('inspector').scrollTop=detail
}
function updateFleet(){
  if(!model)return
  const focusedRow=$('sky').querySelector('.dispatch-board button:focus')
  const all=roster()
  $('fleetButton').textContent='✧　Fleet · '+all.length
  if($('fleet').hidden)return
  const rows=visibleFlights(all)
  $('manifest').textContent=rows.length+' of '+all.length+' sessions　 /　'+sector(rows).length+
    ' projects　 /　'+all.filter(t=>t.alert).length+' need you'
  $('mapMode').setAttribute('aria-pressed',fleetView.map)
  $('boardMode').setAttribute('aria-pressed',!fleetView.map)
  $('waiting').setAttribute('aria-pressed',fleetView.waiting)
  drawFlights(rows,all)
  if(focusedRow)$('sky').querySelector('.dispatch-board .selected button')?.focus({preventScroll:true})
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
