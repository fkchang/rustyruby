// Only trusted, local code runs in this opaque-origin iframe. Interpret data,
// never expressions from the worker. Draw diagrams after their tab is visible.
'use strict'
const all=(root,selector)=>Array.from(root.querySelectorAll(selector))
const page=document.querySelector('main')
// A text page should never have to load a diagram engine. Keep the source
// paths fixed and use the same nonce as this trusted local bootstrap.
const nonce=document.currentScript.nonce
let charts,diagrams,drawnTheme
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
// Chart.js and Mermaid take colors when they draw, so a theme change redraws.
// Light keeps the colors those libraries ship with.
const root=document.documentElement
const systemDark=matchMedia('(prefers-color-scheme:dark)')
const color=name=>getComputedStyle(root).getPropertyValue('--'+name).trim()
const theme=()=>root.dataset.theme==='system'?(systemDark.matches?'dark':'light'):root.dataset.theme
let shown=theme()
function chartConfig(box){
  if(theme()==='light'){
    Chart.defaults.color='#666'
    Chart.defaults.borderColor='rgba(0,0,0,0.1)'
    return JSON.parse(box.dataset.chart)
  }
  Chart.defaults.color=color('muted')
  Chart.defaults.borderColor=color('line')
  // StreamWeaver writes this faint black grid into every chart.
  return JSON.parse(box.dataset.chart.replaceAll('"rgba(0,0,0,0.05)"',JSON.stringify(color('line'))))
}
function diagramColors(){
  if(drawnTheme===theme())return
  drawnTheme=theme()
  const settings={startOnLoad:false,securityLevel:'strict',theme:'neutral',maxTextSize:18000}
  if(drawnTheme!=='light')Object.assign(settings,{theme:'base',themeVariables:{
    darkMode:getComputedStyle(root).colorScheme==='dark',background:color('page'),
    primaryColor:color('sunken'),primaryTextColor:color('text'),primaryBorderColor:color('field-line'),
    secondaryColor:color('tint'),tertiaryColor:color('chrome'),lineColor:color('muted'),textColor:color('text'),
    titleColor:color('text'),signalColor:color('muted'),
    edgeLabelBackground:color('page'),noteBkgColor:color('warn-bg'),noteTextColor:color('warn-text'),noteBorderColor:color('warn-line')
  }})
  mermaid.initialize(settings)
}
// An agent can set a background without a text color. Text that still has the
// theme's color then needs a dark or white one. Colors it did set stay.
const channels=value=>value.startsWith('rgb')?value.match(/[\d.]+/g).map(Number):null
const blend=([r,g,b,a=1],under)=>[r,g,b].map((v,i)=>v*a+under[i]*(1-a))
const luminance=rgb=>rgb.map(v=>(v/=255)<=.04045?v/12.92:((v+.055)/1.055)**2.4)
  .reduce((sum,v,i)=>sum+v*[.2126,.7152,.0722][i],0)
function contrast(a,b){
  const [low,high]=[luminance(a),luminance(b)].sort((x,y)=>x-y)
  return (high+.05)/(low+.05)
}
const ownText=el=>Array.from(el.childNodes).some(node=>node.nodeType===3&&node.data.trim())
// Use a gradient's average color. Canvases are written for a light page, so
// treat a picture, or a gradient in other color formats, as light.
function imageColor(image){
  const stops=(image.match(/rgba?\([^)]*\)/g)||[]).map(channels)
  if(!stops.length||image.includes('url('))return [255,255,255]
  return [0,1,2,3].map(i=>stops.reduce((sum,stop)=>sum+(stop[i]??1),0)/stops.length)
}
function backdrop(el){
  const layers=[]
  for(let at=el;at&&at!==page;at=at.parentElement){
    const style=getComputedStyle(at),layer=channels(style.backgroundColor)
    if(style.backgroundImage!=='none')layers.unshift(imageColor(style.backgroundImage))
    if(layer)layers.unshift(layer)
  }
  return layers.reduce((under,layer)=>blend(layer,under),channels(getComputedStyle(document.body).backgroundColor))
}
const textColors=['text','muted','accent','active-text','on-primary','warn-text','danger-text','working']
const ownColors=new Map()
function setText(el,property,value){
  if(!ownColors.has(el))ownColors.set(el,[property,el.style.getPropertyValue(property),el.style.getPropertyPriority(property)])
  el.style.setProperty(property,value,'important')
}
function fixText(el,behind,property,now=channels(getComputedStyle(el)[property])){
  const themed=textColors.some(name=>{
    const hex=color(name)
    return now&&[1,3,5].every((at,i)=>parseInt(hex.slice(at,at+2),16)===now[i])
  })
  if(!themed||contrast(now.slice(0,3),behind)>=4.5)return
  const dark=[23,33,31],white=[255,255,255]
  const best=contrast(dark,behind)>contrast(white,behind)?dark:white
  setText(el,property,`rgb(${best})`)
  return true
}
function readableText(){
  for(const [el,own] of ownColors)el.style.setProperty(...own)
  ownColors.clear()
  if(theme()==='light')return
  // Read every color first. A changed color is inherited, so text inside that
  // was already right needs its own color back.
  const texts=all(page,'[style*=background],[style*=background] *')
    .filter(el=>!el.closest('svg')&&ownText(el))
    .map(el=>({el,behind:backdrop(el),was:getComputedStyle(el).color}))
  for(const {el,behind,was} of texts)
    if(!fixText(el,behind,'color',channels(was))&&getComputedStyle(el).color!==was)setText(el,'color',was)
}
// SVG text has no parent background, so find the last shape drawn behind it.
function readableDiagram(svg){
  if(theme()==='light')return
  const base=channels(getComputedStyle(document.body).backgroundColor)
  const shapes=[]
  for(const el of all(svg,'rect,polygon,circle,ellipse,.node path,text,tspan,foreignObject *')){
    if(el.closest('defs,.edgeLabel'))continue
    const box=el.getBoundingClientRect()
    if(el.matches('rect,polygon,circle,ellipse,path')){
      const style=getComputedStyle(el),fill=channels(style.fill)
      if(fill)shapes.push({box,fill:[...fill.slice(0,3),(fill[3]??1)*style.fillOpacity*style.opacity]})
    }else if(ownText(el)){
      const x=box.x+box.width/2,y=box.y+box.height/2
      const behind=shapes.filter(({box:b})=>x>=b.left&&x<=b.right&&y>=b.top&&y<=b.bottom)
        .reduce((under,shape)=>blend(shape.fill,under),base)
      fixText(el,behind,el.closest('foreignObject')?'color':'fill')
    }
  }
}
function repaint(){
  if(shown===theme())return
  shown=theme()
  for(const box of all(page,'[data-drawn]')){
    if(box.tagName==='CANVAS')window.Chart?.getChart(box)?.destroy()
    delete box.dataset.drawn
  }
  readableText()
  draw()
}
systemDark.addEventListener('change',repaint)
window.addEventListener('message',event=>{
  if(event.source!==parent||event.data?.type!=='theme')return
  root.dataset.theme=event.data.value
  repaint()
})
let sequence=0
new ResizeObserver(()=>draw()).observe(page)
async function draw(){
  for(const box of all(page,'[data-sw-mermaid-code], canvas[data-chart]')){
    if(box.dataset.drawn||!box.getClientRects().length)continue
    box.dataset.drawn='true'
    try{
      if(box.tagName==='CANVAS'){
        await (charts??=library('/chart.js'))
        // A theme change while the library loads can ask for the same chart twice.
        if(!box.isConnected||Chart.getChart(box))continue
        new Chart(box,chartConfig(box))
        parent.postMessage({type:'chart-ready'},'*')
      }else{
        await (diagrams??=library('/mermaid.js'))
        if(!box.isConnected)continue
        diagramColors()
        const {svg}=await mermaid.render('graph'+(++sequence),box.dataset.swMermaidCode)
        box.innerHTML=svg
        readableDiagram(box.firstElementChild)
      }
    }catch(e){
      const issue=document.createElement('p')
      issue.textContent='Unable to draw this '+(box.tagName==='CANVAS'?'chart':'diagram')+'. Ask Codex to correct it.'
      box.replaceWith(issue)
    }
  }
}
function hydrate(active=[]){
readableText()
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
