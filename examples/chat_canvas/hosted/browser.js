'use strict'
// Only the trusted desk holds the draft text and sends messages to the host.
// Key by the run nonce so even a resumed conversation starts with a clean page.
const previews=new Map(), bridge=window.webkit?.messageHandlers?.preview
const composer=$('noteDialog')
let currentPage, composing, lastPlacement='', observer
const chosenTab=()=>model?.tabs.find(t=>t.id===active)
function pageFor(t){
  if(!previews.has(t.run))previews.set(t.run,{key:t.run,notes:[],url:'',open:false})
  return previews.get(t.run)
}
function localURL(value){
  const text=value.trim()
  if(!/^(?:http:\/\/)?(?:localhost|127\.0\.0\.1):\d{1,5}(?:[/?#]|$)/i.test(text))return
  try{
    const url=new URL(/^http:/i.test(text)?text:'http://'+text)
    if(url.port&&url.port!=='0'&&url.port!==location.port&&!url.username&&!url.password)return url.href
  }catch{}
}
function command(op,extra={}){
  if(bridge&&currentPage)bridge.postMessage({op,key:currentPage.key,...extra})
}
function placeBrowser(navigate=false){
  if(!bridge)return
  const p=currentPage, box=$('surface').getBoundingClientRect()
  const visible=p?.open&&p.url&&box.width>0&&box.height>0&&$('fleet').hidden&&
    !document.querySelector('dialog[open]')&&!panes.get(active)?.contentDocument?.querySelector('dialog[open]')
  const next=visible?{key:p.key,x:box.x,y:box.y,width:box.width,height:box.height}:{key:''}
  const signature=JSON.stringify(next)
  if(!navigate&&signature===lastPlacement)return
  lastPlacement=signature
  bridge.postMessage({op:'place',...next,...(visible?{url:p.url,position:p.position||[],navigate}:{})})
}
// Keep hints inside the toolbar, above the separate native page view.
const tools=$('browserTools')
function showBrowserHint(){
  const control=tools.querySelector('button:hover')||tools.querySelector('button:focus-visible')
  $('browserHint').textContent=control?.title||''
}
for(const event of ['pointerover','pointerleave','focusin','focusout']){
  tools.addEventListener(event,showBrowserHint)
}
function labelBrowser(){
  const p=currentPage
  if(!p)return
  const t=chosenTab()
  if(!t||p.key!==t.run)return
  const suggestion=t.previewRequest
  const proposed=suggestion&&suggestion.at!==p.seen&&localURL(suggestion.url)
  $('browserToggle').textContent=proposed?'Preview :'+new URL(proposed).port:'Browser'
  $('browserToggle').title=proposed?'Open the agent’s suggested page at '+proposed:
    p.open?'Hide the preview and return to this session.':'Open this tab’s local preview (⌘L).'
  $('browserToggle').setAttribute('aria-pressed',!!p.open)
  $('pickElement').disabled=!p.url||!!p.loading||p.notes.length>=8||!!p.sending
  $('pickElement').setAttribute('aria-pressed',!!p.inspect)
  $('pickElement').textContent=p.inspect?'Cancel annotation':'⌖ Annotate'
  $('pickElement').title=p.inspect?'Stop selecting elements (Esc).':
    p.notes.length>=8?'Send or remove a note before adding more.':
    !p.url?'Open a page first to annotate it.':'Select an element to comment on. Review before sending.'
  $('reviewNotes').title=p.notes.length?'Review, edit or send this tab’s annotations.':'Use Annotate to create a note first.'
  $('reviewNotes').textContent='Notes · '+p.notes.length
  $('reviewNotes').disabled=!p.notes.length||!!p.sending
  $('focusBrowser').textContent=p.focus?'Show chat':'Expand'
  $('focusBrowser').title=p.focus?'Show chat beside the page.':'Hide chat and give the page the full window.'
  $('leaveBrowser').title=t.kind==='shell'?'Hide the page and return to the terminal.':'Return to Session Tabs and the working canvas.'
  $('leaveBrowser').textContent=t.kind==='shell'?'Terminal':'Panels'
  $('backPage').disabled=!p.back
  $('nextPage').disabled=!p.forward
  $('reloadPage').disabled=!p.url
  showBrowserHint()
  $('browserStatus').textContent=p.error||(p.inspect?'Click an element to comment. Esc cancels.':
    p.loading?'Loading…':p.receipt||('Preview · '+groupOf(t.group).name))
}
function updateBrowser(navigate=false){
  if(!model)return
  if(!bridge)return layouts.sync()
  for(const key of previews.keys())if(!model.tabs.some(t=>t.run===key)){
    previews.delete(key)
    bridge.postMessage({op:'forget',key})
  }
  const t=chosenTab(), p=t&&!model.review?pageFor(t):null
  if(composer.open&&p!==composing)composer.close()
  if(currentPage!==p){
    currentPage=p
    $('address').value=p?.draft??p?.url??''
    observer?.disconnect()
    const frame=panes.get(active)
    if(frame){
      const bind=()=>{
        if(frame!==panes.get(active))return
        observer?.disconnect()
        observer=new MutationObserver(()=>placeBrowser())
        observer.observe(frame.contentDocument,{subtree:true,attributes:true,attributeFilter:['open']})
        frame.contentDocument.body?.classList.toggle('with-preview',!!currentPage?.open)
      }
      frame.addEventListener('load',bind,{once:true})
      bind()
    }
  }
  if(p?.request&&p.request===t.browserReceipt?.id){
    const status=t.browserReceipt.status
    if(status==='confirmed'){
      p.receipt=provider(t)+' received your feedback'
      p.notes=[];p.sending=false;p.request=null
    }else if(status==='unconfirmed'){
      p.receipt='Delivery unconfirmed. Check the terminal before resending.'
      // A late echo must never clear drafts once the user can edit them again.
      p.request=null
      p.sending=false
    }
  }
  const show=!!p?.open
  $('surface').textContent=p?.url?'':'Enter a local development URL above.'
  $('browserToggle').hidden=!t
  $('browserTools').hidden=$('surface').hidden=!show
  $('right').hidden=show
  document.body.classList.toggle('browsing',show)
  document.body.classList.toggle('pageFocus',show&&!!p.focus)
  panes.get(active)?.contentDocument?.body?.classList.toggle('with-preview',show)
  layouts.sync()
  labelBrowser()
  placeBrowser(navigate)
}
function visit(text){
  const p=currentPage
  if(!p)return
  const url=localURL(text)
  p.open=true
  if(!url){
    p.error='Use http://localhost:PORT or http://127.0.0.1:PORT.'
    updateBrowser()
    return
  }
  Object.assign(p,{url,draft:null,position:[],loading:true,error:'',inspect:false})
  $('address').value=url
  updateBrowser(true)
}
window.previewLocation=()=>{
  if(!currentPage||!$('fleet').hidden||document.querySelector('dialog[open]'))return
  currentPage.open=true
  updateBrowser()
  $('address').focus()
  $('address').select()
}
$('browserToggle').onclick=()=>{
  const p=currentPage, proposal=chosenTab()?.previewRequest
  if(!p)return
  if(proposal&&p.seen!==proposal.at&&localURL(proposal.url)){
    p.seen=proposal.at;visit(proposal.url)
  }else if(p.open)$('leaveBrowser').click()
  else if(p.url){p.open=true;updateBrowser()}
  else window.previewLocation()
}
$('address').oninput=()=>{if(currentPage)currentPage.draft=$('address').value}
$('browserTools').onsubmit=e=>{e.preventDefault();visit($('address').value)}
$('leaveBrowser').onclick=()=>{
  if(currentPage.layout?.key==='b'&&!layouts.open('r'))return
  currentPage.open=false;updateBrowser()
  focusPane(chosenTab(),false)
}
$('focusBrowser').onclick=()=>{
  if(!currentPage.focus&&chosenTab().kind!=='shell')return layouts.open('b')
  currentPage.focus=!currentPage.focus
  updateBrowser()
}
for(const [buttonId,op] of [['backPage','back'],['nextPage','forward'],['reloadPage','reload']]){
  $(buttonId).onclick=()=>command(op)
}
$('pickElement').onclick=()=>{
  currentPage.inspect=!currentPage.inspect
  currentPage.error=''
  command('inspect',{on:currentPage.inspect})
  labelBrowser()
}
window.addEventListener('message',e=>{
  if(e.origin===location.origin&&e.source===panes.get(active)?.contentWindow&&
     e.data?.type==='local-link'&&currentPage&&typeof e.data.url==='string')visit(e.data.url)
})
window.browserEvent=(key,event)=>{
  const p=previews.get(key)
  if(!p)return
  if(event.target){
    if(p!==currentPage||!p.open||composer.open||p.sending||p.notes.length>=8)return
    p.notes.push({...event.target,text:'',include:false})
    p.receipt=''
    reviewNotes(p)
  }else{
    if(event.url&&!localURL(event.url))return
    Object.assign(p,event)
    if(event.loading)p.error=''
    if(event.url&&p===currentPage&&p.draft==null)$('address').value=p.url
  }
  if(p===currentPage)labelBrowser()
}
new ResizeObserver(()=>placeBrowser()).observe($('surface'))
new MutationObserver(()=>placeBrowser()).observe(document.body,{subtree:true,attributes:true,attributeFilter:['open','hidden']})

function noteCard(note,i,p){
  const card=node('article','')
  const remove=button('Remove',()=>{p.notes.splice(i,1);if(p.notes.length)reviewNotes(p);else composer.close();labelBrowser()},'Discard this annotation and its screenshot.')
  remove.disabled=p.sending
  card.append(remove,node('strong','',(i+1)+' · '+note.tag+' '+(note.element_text||note.label||'')),node('small','',note.url))
  const editor=node('textarea','')
  editor.rows=2;editor.maxLength=800;editor.placeholder='What should change?'
  editor.value=note.text;editor.disabled=p.sending
  editor.oninput=()=>{note.text=editor.value;sendAvailability(p)}
  card.append(editor)
  const details=node('details','')
  details.append(node('summary','','Element details · '+note.selector),
    node('pre','',[note.breadcrumb,note.context,note.label,'Viewport '+note.viewport,'Box '+note.box,note.css].join('\n')))
  card.append(details)
  if(note.image){
    const image=node('img','');image.src='data:image/jpeg;base64,'+note.image;image.alt='Element preview'
    const label=node('label',''),check=node('input','')
    check.type='checkbox';check.checked=note.include;check.disabled=p.sending
    check.onchange=()=>note.include=check.checked
    label.append(check,' Include screenshot with feedback')
    card.append(image,label)
  }
  return card
}
function sendAvailability(p){
  const t=chosenTab()
  const reason=p.sending?'Sending feedback…':t.kind==='shell'||t.restricted?'An agent tab is required.':
    p.notes.some(n=>!n.text.trim())?'Write a comment for each element before sending.':''
  $('sendNotes').disabled=!!reason
  $('sendNotes').title=reason||'Send all comments, element details and selected screenshots to '+provider(t)+'.'
  $('pickMore').disabled=p.sending||p.notes.length>=8
}
function reviewNotes(p){
  composing=p
  const t=chosenTab()
  $('noteHeading').textContent=groupOf(t.group).name+' · '+title(t)
  $('sendNotes').textContent='Send '+p.notes.length+' to '+provider(t)
  $('noteIssue').textContent=t.kind==='shell'||t.restricted?'An agent tab is required to send notes.':p.receipt||''
  $('noteList').replaceChildren(...p.notes.map((note,i)=>noteCard(note,i,p)))
  sendAvailability(p)
  if(!composer.open)openDialog(composer)
  placeBrowser()
  $('noteList').querySelector('article:last-child textarea')?.focus()
}
$('reviewNotes').onclick=()=>reviewNotes(currentPage)
$('keepNotes').onclick=()=>composer.close()
$('pickMore').onclick=()=>{
  composer.close()
  placeBrowser()
  $('pickElement').click()
}
$('sendNotes').onclick=async()=>{
  const p=composing, t=chosenTab()
  if(p!==currentPage||p.sending||!t||p.key!==t.run)return
  const notes=p.notes.map(({include,image,...note})=>include?{...note,image}:note)
  p.sending=true
  reviewNotes(p)
  try{
    const res=await fetch('/browser-notes',{method:'POST',headers,body:JSON.stringify({id:t.id,key:t.key,run:t.run,notes})})
    if(!res.ok)throw Error(res.status===409?'Agent unavailable. Check the chat and try again.':'Check the notes and screenshot sizes.')
    p.request=(await res.json()).request
    p.receipt='Sent · awaiting confirmation from '+provider(t)
    if(composing===p&&composer.open)composer.close()
    if(p===currentPage)updateBrowser()
  }catch(error){
    p.sending=false
    p.receipt=error.message
    if(composing===p&&composer.open)reviewNotes(p)
  }
  if(p===currentPage)labelBrowser()
}
