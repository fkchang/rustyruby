'use strict'
const token = document.currentScript.dataset.token
const $ = id => document.getElementById(id)
const reviewing=!!document.querySelector('main.archive')
const hosted = !!$('terminal')
const terminalName = ({shell:'Shell',pi:'Pi',codex:'Codex'})[window.frameElement?.kind] || 'Claude Code'
if(hosted)$('provider').dataset.pilot=window.frameElement?.kind||'claude'
const frame = document.querySelector('iframe')
const labels = ['Decide','Brief','Findings','Decided','Artifacts','Trail']
let state, current, selected, sending = false
const restored=window.frameElement?.checkpoint
const drafts = new Map(restored?.drafts)
let formState=restored?.formState
current=restored?.current
window.checkpoint=()=>({current,collapsed:panels.collapsed,drafts:Array.from(drafts),revision:selected?.id,latest:state?.artifacts.at(-1)?.id,formState})
window.addEventListener('message',e=>{
  if(e.source===frame.contentWindow&&e.origin==='null'&&e.data?.type==='fields'&&e.data.id===selected?.id)
    formState=e.data
})
frame.addEventListener('load',()=>{
  if(formState&&formState.id===selected?.id)frame.contentWindow.postMessage(formState,'*')
})
function element(tag, text, cls) {
  const el = document.createElement(tag)
  if (text != null) el.textContent = text
  if (cls) el.className = cls
  return el
}
function button(text, action, cls, hint) {
  const el = element('button', text, cls)
  if(hint) el.title = hint
  el.onclick = action
  return el
}
function jump(turn) {
  const line = $('turn'+turn)
  if(hosted){
    const msg=state.chat[turn-1]
    readDocument(msg.text, msg.role+' · Turn '+turn)
    return
  }
  line.scrollIntoView({block:'center'})
  line.animate([{background:getComputedStyle(document.documentElement).getPropertyValue('--flash')}, {background:'transparent'}], 1700)
}
const link = turn => button('In chat ↗', () => jump(turn), 'source', 'Jump to this turn in the conversation.')
// The canvas has no access to this page, so it is told the theme by name.
function sendTheme(){
  frame.contentWindow.postMessage({type:'theme',value:document.documentElement.dataset.theme},'*')
}
frame.addEventListener('load',()=>{frame.className='';sendTheme()})
window.addEventListener('message',event=>{
  if(event.origin!==location.origin||event.source!==parent||event.data?.type!=='theme')return
  document.documentElement.dataset.theme=event.data.value
  sendTheme()
})
function display(a) {
  if (!a || selected?.id === a.id) return
  selected = a
  $('title').textContent = a.id==='direction'?a.title:'v'+(state.artifacts.findIndex(item=>item.id===a.id)+1)+' · '+a.title
  $('placeholder').hidden = true
  $('source').disabled = false
  frame.hidden = false
  frame.className = 'loading'
  frame.src = '/view/'+token+'?id='+a.id
  $('latest').hidden = !state.artifacts.length||a.id === state.artifacts.at(-1).id
}
let disconnected=false
function activity(){
  if(reviewing){$('status').classList.remove('is-done');$('status').textContent='Read only';return}
  const busy=state && state.status!=='Ready'
  const started=Date.parse(state?.started)
  const ended=Date.parse(state?.finished)
  const seconds=Math.max(0,Math.floor(((ended||Date.now())-started)/1000))
  const waiting=hosted && (state?.status.startsWith('Waiting for ') || state.status.startsWith('Check ') || ['Status unavailable','Session ended'].includes(state?.status))
  const label=disconnected?'Disconnected':waiting?(state.status.startsWith('Waiting for ')?'Needs you':state.status):busy?'Working':sending?'Sending':state?.error?'Failed':
    !hosted&&state?.questions.length?'Needs you':ended?(terminalName==='Codex'?'Done':'Done · '+seconds+'s'):state?'Ready':'Connecting…'
  $('status').classList.toggle('is-done',label==='Done'||label.startsWith('Done · '))
  $('status').textContent=label
  $('activity').hidden=!!state&&!busy&&!sending&&!disconnected
  $('activity').className=disconnected||waiting?'offline':'busy'
  const stage=disconnected?'Workspace unreachable · reconnecting':busy?state.status:sending?'Sending message':'Connecting to workspace'
  if($('stage').textContent!==stage)$('stage').textContent=stage
  $('elapsed').textContent=busy&&terminalName!=='Codex'&&Number.isFinite(seconds)?seconds+'s':''
  const hint=disconnected?'Turn status unknown. Your draft is still here.':
    busy&&seconds>=20&&stage.includes('Codex')?'The local service is responding. Codex has up to 150 seconds to reply.':''
  $('hint').hidden=!hint
  $('hint').textContent=hint
}
setInterval(()=>{if(!window.frameElement?.hidden && state?.status!=='Ready')activity()},1000)
function receipt(){
  if(!hosted || !state)return
  const status=state.delivery?.status
  const bar=$('receipt')
  let message=''
  if(status==='pending')message=terminalName==='Codex'?'Waiting for Codex to finish the turn and confirm your answer…':'Waiting for '+terminalName+' to confirm your answer…'
  else if(sending && status!=='confirmed')message='Sending your answer…'
  else if(status==='unconfirmed')message='Delivery unconfirmed. Check the terminal before retrying. Your answer is saved.'
  else if(status==='confirmed' && current===3 && state.decided[0]?.source==='panel')message=terminalName+' received your answer · '+new Date(state.delivery.at*1000).toLocaleTimeString()
  else if(current===0 && state.questions.length && state.status!=='Ready')
    message=state.status.endsWith(' working')?'Send becomes available when the agent finishes.':state.status+' · Sending paused.'
  bar.classList.toggle('warning',status==='unconfirmed')
  bar.textContent=message
}
function controls(){
  activity()
  receipt()
  const busy=disconnected||sending||state?.delivery?.status==='pending'||state?.status!=='Ready'
  $('send').disabled=busy
  document.querySelectorAll('#detail .primary').forEach(el=>el.disabled=busy)
  document.querySelectorAll('.decision input,.decision textarea').forEach(el=>el.disabled=sending||state?.delivery?.status==='pending')
}
function render(next){
  if(state && next.version<=state.version)return
  const old=state
  state=next
  panels.update(old,next)
  $('provider').textContent=reviewing?'Recorded turns':hosted?terminalName:state.fixture?'Offline fixture':'Codex CLI · ChatGPT'
  $('error').textContent=state.error||''
  const log=$('messages'), follow=log.scrollHeight-log.scrollTop-log.clientHeight<80
  state.chat.slice(old?.chat.length||0).forEach(({role,text},n)=>{
    const line=element('div');line.id='turn'+(log.children.length+1)
    if(role==='You')line.append(element('p',text,'user'))
    else line.append(element('small',state.fixture?'Fixture':role),element('p',text))
    log.append(line)
  })
  $('intro').hidden=!!state.chat.length; log.hidden=!state.chat.length
  if(reviewing&&!state.chat.length)$('intro').textContent='No turns recorded. Terminal scrollback is not saved.'
  if(follow||!old)log.scrollTop=log.scrollHeight
  if(revealDecision && state.questions.length){current=0;revealDecision=false}
  if(current==null || (old && !old.questions.length && state.questions.length && current===1))current=state.questions.length?0:1
  if(old?.questions.length && !state.questions.length && current===0) current=3
  if(!old || JSON.stringify(old.questions)!==JSON.stringify(state.questions) || old.trail.length!==state.trail.length || old.chat.length!==state.chat.length || old.artifacts.length!==state.artifacts.length)details()
  if(state.artifacts.length!==old?.artifacts.length){
    if(!old && restored?.revision==='direction')openDesign()
    else if(!old && restored?.revision && restored.revision!==restored.latest)display(state.artifacts.find(a=>a.id===restored.revision))
    else if(!old || selected?.id===old.artifacts.at(-1)?.id)display(state.artifacts.at(-1))
    else $('latest').hidden=false
  }
  controls()
}
async function request(payload){
  const headers={'X-Workspace':token,'Content-Type':'application/json'}
  const controller=new AbortController()
  const timeout=setTimeout(()=>controller.abort(),payload?.answers?25000:5000)
  let response
  try{
    response=await fetch('/state?'+(state?.version??''),{headers,method:payload?'POST':'GET',body:JSON.stringify(payload),signal:controller.signal})
  }finally{clearTimeout(timeout)}
  if(response.status===204)return
  if(!response.ok)throw Error('Message not sent. Check the session and retry.')
  render(await response.json())
}
async function submit(payload){
  if(disconnected||sending||state?.delivery?.status==='pending'||(!payload.decision&&state?.status!=='Ready'))return
  sending=true;controls()
  try{
    await request(payload)
    if(payload.message && $('prompt').value===payload.message)$('prompt').value=''
  }catch(e){
    $('error').textContent=payload.decision?'Could not update decision. Check the current card.':hosted?'Could not confirm delivery. Check the terminal before retrying.':e.message
  }
  finally{sending=false;controls()}
}
let documentText='',previewVersion=0
async function refreshPreview(){
  const version=++previewVersion
  const mode=$('format').value
  const raw=()=> $('document').replaceChildren(element('pre',documentText))
  if(mode==='text')return raw()
  $('document').textContent='Rendering…'
  try{
    const res=await fetch('/preview',{method:'POST',headers:{'X-Workspace':token,'Content-Type':'application/json'},
      body:JSON.stringify({mode,text:documentText})})
    if(!res.ok)throw Error()
    const result=await res.json()
    // Only the host's allowlisted formatter creates this markup.
    if(version===previewVersion)$('document').innerHTML=result.html
  }catch{
    if(version===previewVersion){raw();$('document').prepend(element('p','Preview unavailable. Showing plain text.'))}
  }
}
function readDocument(text,title,mode){
  documentText=text
  $('reader-title').textContent=title
  $('format').value=mode||(/^#\+|^\*+\s+[^*]/im.test(text)&&!/^\*\*[^*]+\*\*/m.test(text)?'org':'markdown')
  $('reader').showModal()
  $('reader').scrollTop=0
  refreshPreview()
}
$('format').onchange=refreshPreview
$('file').onchange=async()=>{
  const file=$('file').files[0]
  if(!file)return
  $('file').value=''
  if(file.size>256000){$('error').textContent='Choose a document under 256 KB.';return}
  const mode={org:'org',md:'markdown',markdown:'markdown',rb:'ruby',txt:'text'}[file.name.split('.').pop().toLowerCase()]
  readDocument(await file.text(),file.name,mode||'text')
}
function source(a){readDocument(a.dsl,a.title,'ruby')}
async function openDesign(){
  const res=await fetch('/design',{headers:{'X-Workspace':token}})
  if(!res.ok){$('error').textContent='Design note unavailable.';return}
  panels.show('canvas')
  display(await res.json())
}
$('design').onclick=openDesign
$('source').onclick=()=>source(selected)
$('latest').onclick=()=>display(state.artifacts.at(-1))
$('close').onclick=()=>$('reader').close()
$('send').onclick=()=>{if($('prompt').value.trim())submit({message:$('prompt').value})}
$('prompt').onkeydown=e=>{if(e.key==='Enter'&&!e.shiftKey&&!e.isComposing){e.preventDefault();$('send').click()}}
$('example').onclick=()=>{$('prompt').value=$('example').textContent;$('prompt').focus()}

for(const id of ['vertical','horizontal']){
  const splitter=$(id)
  splitter.onpointerdown=e=>{splitter.setPointerCapture(e.pointerId);document.body.classList.add('drag')}
  splitter.onlostpointercapture=()=>{
    document.body.classList.remove('drag')
    if(!hosted)return
    const vertical=id==='vertical'
    const ratio=vertical?splitter.offsetLeft/innerWidth:splitter.offsetTop/innerHeight
    const value=Math.max(10,Math.min(90,Math.round(ratio*100)))
    parent.postMessage({type:'split',key:vertical?'columns':'rows',value},location.origin)
  }
  splitter.onpointermove=e=>{
    if(!splitter.hasPointerCapture(e.pointerId))return
    if(id==='vertical')document.querySelector('main').style.gridTemplateColumns=Math.max(300,Math.min(innerWidth-420,e.clientX))+'px 7px 1fr'
    else document.querySelector('aside').style.gridTemplateRows=Math.max(130,Math.min(innerHeight-180,e.clientY))+'px 7px 1fr'
  }
}
let revealDecision=false
window.addEventListener('message',event=>{
  if(event.source!==parent||event.origin!==location.origin||event.data?.type!=='activate')return
  revealDecision=event.data.decide
  if(revealDecision)panels.show('session')
  if(revealDecision && state?.questions.length){
    current=0;details();$('detail').scrollTop=0
    revealDecision=false
  }
})
async function poll(){
  if(window.frameElement?.hidden){setTimeout(poll,500);return}
  try{
    await request()
    if(disconnected){disconnected=false;controls()}
  }catch(e){disconnected=true;controls()}
  if(reviewing&&!disconnected)return
  setTimeout(poll,hosted?500:state?.status==='Ready'?2000:450)
}
poll()
if(!reviewing)$('prompt').focus()
// Never let a view choose a route, revision, prompt or executable payload.
window.addEventListener('message',async event=>{
  if(reviewing || event.source!==frame.contentWindow || event.origin!=='null' || event.data?.type!=='apply')return
  const id=selected.id
  let html=null
  try{
    const response=await fetch('/interact',{method:'POST',headers:{'X-Workspace':token,'Content-Type':'application/json'},
      body:JSON.stringify({id,fields:event.data.fields})})
    if(response.ok)html=(await response.json()).html
  }finally{
    if(selected.id===id)frame.contentWindow.postMessage({type:'render',html},'*')
  }
})
window.addEventListener('message',event=>{
  if(event.source===frame.contentWindow && event.data?.type==='chart-ready')frame.dataset.chart='ready'
  if(event.source===frame.contentWindow && ['passed','failed'].includes(event.data))frame.dataset.checked=event.data
})
