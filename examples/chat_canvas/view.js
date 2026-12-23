// Only trusted, local code runs in this opaque-origin iframe. Interpret data,
// never expressions from the worker. Draw diagrams after their tab is visible.
'use strict'
const all=(root,selector)=>Array.from(root.querySelectorAll(selector))
const page=document.querySelector('main')
// A text page should never have to load a diagram engine. Keep the source
// paths fixed and use the same nonce as this trusted local bootstrap.
const nonce=document.currentScript.nonce
let charts,diagrams
function library(src){
  return new Promise((resolve,reject)=>{
    const script=document.createElement('script')
    script.nonce=nonce
    script.src=src
    script.onload=resolve
    script.onerror=reject
    document.head.append(script)
  })
}
let sequence=0
new ResizeObserver(()=>draw()).observe(page)
async function draw(){
  for(const box of all(page,'[data-sw-mermaid-code], canvas[data-chart]')){
    if(box.dataset.drawn||!box.getClientRects().length)continue
    box.dataset.drawn='true'
    try{
      if(box.tagName==='CANVAS'){
        await (charts??=library('/chart.js'))
        if(!box.isConnected)continue
        new Chart(box,JSON.parse(box.dataset.chart))
        parent.postMessage({type:'chart-ready'},'*')
      }else{
        await (diagrams??=library('/mermaid.js').then(()=>mermaid.initialize({
          startOnLoad:false,securityLevel:'strict',theme:'neutral',maxTextSize:18000
        })))
        if(!box.isConnected)continue
        const {svg}=await mermaid.render('graph'+(++sequence),box.dataset.swMermaidCode)
        box.innerHTML=svg
      }
    }catch(e){
      const issue=document.createElement('p')
      issue.textContent='Unable to draw this '+(box.tagName==='CANVAS'?'chart':'diagram')+'. Ask Codex to correct it.'
      box.replaceWith(issue)
    }
  }
}
function hydrate(active=[]){
for(const link of all(page,'.sw-sidebar-toc__link[data-sw-toc-target]')){
  link.tabIndex=0
  link.setAttribute('role','link')
  link.onclick=()=>document.getElementById(link.dataset.swTocTarget)?.scrollIntoView()
  link.onkeydown=e=>{if(e.key==='Enter')link.click()}
}
for(const svg of all(page,'svg.sgr-diagram')){
  const figure=document.createElement('div'),tools=document.createElement('div')
  figure.className='figure';tools.className='figure-tools'
  const original=Number(svg.getAttribute('width'))||svg.viewBox.baseVal.width
  figure.style.setProperty('--original',Math.min(3600,original)+'px')
  const toggle=document.createElement('button')
  toggle.textContent='Actual size'
  toggle.onclick=()=>{
    toggle.textContent=figure.classList.toggle('zoomed')?'Fit width':'Actual size'
  }
  const title=svg.querySelector('title')?.textContent||'Diagram'
  svg.setAttribute('aria-label',title)
  svg.setAttribute('role','img')
  tools.append(toggle,title)
  svg.replaceWith(figure,tools)
  figure.append(svg)
}
let group=0
for(const tabs of all(page,'.sw-tabs')){
  const buttons=all(tabs,':scope > .sw-tabs-list > button')
  const panels=all(tabs,':scope > .sw-tab-panel')
  function activate(n){
    panels.forEach((p,i)=>p.hidden=i!==n)
    buttons.forEach((b,i)=>{b.classList.toggle('sw-tab-active',n===i);b.setAttribute('aria-pressed',n===i)})
  }
  buttons.forEach((b,i)=>b.onclick=()=>{activate(i);draw()})
  activate(active[group++]||0)
}
for(const box of all(page,'.sw-collapsible')){
  const header=box.querySelector('.sw-collapsible-header'), content=box.querySelector('.sw-collapsible-content')
  if(!header||!content)continue
  header.tabIndex=0;header.setAttribute('role','button')
  function toggle(open){
    content.hidden=!open;header.setAttribute('aria-expanded',open)
    const icon=header.querySelector('.sw-collapsible-icon')
    if(icon)icon.textContent=open?'▾  ':'▸  '
  }
  toggle(box.dataset.open==='yes')
  header.onclick=()=>{toggle(content.hidden);draw()}
  header.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();header.click()}}
}
for(const table of all(page,'table')){
  all(table,'thead th').forEach((th,i)=>{
    th.onclick=()=>{
      const body=table.tBodies[0]
      if(!body)return
      const direction=th.dataset.order==='asc'?-1:1
      th.dataset.order=direction===1?'asc':'desc'
      const value=r=>r.cells[i]?.textContent||''
      const rows=Array.from(body.rows).sort((a,b)=>direction*value(a).localeCompare(value(b),undefined,{numeric:true}))
      rows.forEach(row=>body.append(row))
    }
  })
}

const fields=all(page,'[data-key]')
fields.forEach((input,i)=>{
  const value=input.dataset.initial
  input.name=input.dataset.key
  input.id='field-'+i
  const label=input.closest('.sw-field,.checkbox-wrapper')?.querySelector('label')
  if(label)label.htmlFor=input.id
  if(value==null)return
  if(input.type==='checkbox')input.checked=value==='true'
  else if(input.type==='radio')input.checked=value===input.value
  else if(input.tagName!=='SELECT'||value)input.value=value
})
if(document.body.classList.contains('archive')){
  all(page,'input,textarea,select,.sw-button').forEach(control=>control.disabled=true)
  draw()
  return
}
const buttons=all(page,'.sw-button')
if(fields.length&&!buttons.length){
  const apply=document.createElement('button')
  apply.textContent='Apply';apply.className='sw-button';page.append(apply);buttons.push(apply)
}
for(const button of buttons)button.onclick=()=>{
  const values=Object.create(null)
  for(const f of fields){
    if(f.type==='radio'&&!f.checked)continue
    values[f.dataset.key]=f.type==='checkbox'?f.checked:f.value
  }
  values.action=button.textContent.trim()
  buttons.forEach(b=>b.disabled=true)
  button.textContent='Updating…'
  parent.postMessage({type:'apply',fields:values},'*')
}
draw()
}
window.addEventListener('message',event=>{
  if(event.source!==parent||event.data?.type!=='render')return
  if(!event.data.html){
    all(page,'.sw-button').forEach(b=>b.disabled=false)
    const problem=document.createElement('p')
    problem.textContent='Could not update this view. Ask Codex to correct it.'
    page.append(problem)
    return
  }
  const active=all(page,'.sw-tabs-list').map(list=>Array.from(list.children).findIndex(b=>b.classList.contains('sw-tab-active')))
  all(page,'canvas').forEach(el=>window.Chart?.getChart(el)?.destroy())
  page.innerHTML=event.data.html
  hydrate(active)
})
hydrate()

// Keep only field values and chosen tab numbers for a cold return in this
// window. Restoring never presses a button or reruns generated code.
const controls=()=>all(page,'[data-key]').slice(0,80)
const activeTabs=()=>all(page,'.sw-tabs-list').map(list=>Array.from(list.children).findIndex(b=>b.classList.contains('sw-tab-active')))
function remember(){
  const fields=controls().map(input=>[input.value.slice(0,4000),input.checked])
  parent.postMessage({type:'fields',id:Number(new URLSearchParams(location.search).get('id')),fields,tabs:activeTabs()},'*')
}
page.addEventListener('input',remember)
page.addEventListener('click',e=>{if(e.target.closest('.sw-tab-trigger'))remember()})
window.addEventListener('message',e=>{
  if(e.source!==parent||e.data?.type!=='fields')return
  const {fields,tabs}=e.data
  controls().forEach((el,i)=>{if(fields[i]){el.value=fields[i][0];el.checked=fields[i][1]}})
  all(page,'.sw-tabs-list').forEach((list,i)=>list.children[tabs[i]]?.click())
})
