'use strict'
window.panelNavigation=(()=>{
  const composingKey=229
  const commands=[
    {key:'h',name:'Focus workspace sidebar',hint:'⌘⇧F ← ↵',aliases:'groups left'},
    {key:'i',name:'Focus right sidebar',hint:'⌘⇧F → ↵',aliases:'last panel'},
    {key:'u',name:'Focus Session Tabs',hint:'⌘⇧F ↑ ↵',aliases:'decide brief findings'},
    {key:'d',name:'Focus Working Canvas',hint:'⌘⇧F ↓ ↵',aliases:'form fields'},
    {key:'f',name:'Focus terminal',hint:'⌘⇧F J ↵',aliases:'chat'},
    {key:'o',name:'Focus browser',hint:'⌘⇧F B ↵',aliases:'page preview'},
    {key:'j',name:'Focus next panel',hint:'⌘⇧F ] ↵',aliases:'cycle'},
    {key:'k',name:'Focus previous panel',hint:'⌘⇧F [ ↵',aliases:'cycle'}
  ]
  const help=$('panelHint')
  const hints={
    h:'↑ ↓ browse · ← → fold or expand · Enter switches · Esc returns',
    u:'← → switch tabs · Tab enters controls · Esc returns',
    d:'⌘⇧[ / ] switch canvas tabs · Tab moves · Space toggles',
    f:'Tab and Ctrl-X stay in the terminal · ⌘⇧F then arrows and Enter to leave',
    o:'⌘L address · ⌘⇧F then J and Enter for terminal',
    home:'Tab or arrows to choose a panel · Enter to focus · Esc to cancel'
  }
  const pane=()=>panes.get(active)
  const doc=()=>pane()?.contentDocument
  function mark(key){
    help.textContent=hints[key]||hints.home
    if(!currentPage)return
    if(key==='d'||key==='u')currentPage.lastRight=key
    currentPage.region=key
  }
  function canvas(action='enter'){
    const frame=doc().querySelector('#canvas iframe')
    if(!frame||frame.hidden||!frame.getClientRects().length)return false
    pane().contentWindow.focus()
    frame.focus()
    frame.contentWindow.focus()
    pane().contentWindow.navigateCanvas(action)
    mark('d')
    return true
  }
  function visible(key){
    if(key==='home')return true
    if(key==='h')return !document.body.classList.contains('compact')
    if(key==='o')return !!currentPage.open
    if(!['f','u','d'].includes(key))return false
    if(currentPage.focus&&currentPage.open)return false
    const el=doc().querySelector(({u:'#session',d:'#canvas',f:'#terminal'})[key])
    return !!el?.getClientRects().length
  }
  function move(key,target){
    const p=currentPage
    if(key==='i')key=[p.lastRight,'u','d'].find(k=>k&&visible(k))||'u'
    if(key==='j'||key==='k')key=cycle(key==='j'?1:-1,target.page?'o':p.region)
    if(key==='o'&&!p.open){
      if(p.url){p.open=true;updateBrowser()}
      else window.previewLocation()
    }
    if(!visible(key)){
      layouts.refocus(target)
      help.textContent=chosenTab().kind==='shell'
        ?'Shell tabs have no agent panels. Use ⌘⇧F then ← Enter for workspaces.'
        :'Panel hidden. Use ⌘⇧L then Ctrl-A to show all panels.'
      return
    }
    if(p.region!==key)p.returnTo={target,key:p.region}
    if(key==='h'){
      const row=$('groups').querySelector('button.active')||$('groups').querySelector('.row .grow')
      row?.focus()
    }else if(key==='o'){
      if(p.url)command('focusPage')
      else $('address').focus()
    }else{
      pane().contentWindow.focus()
      if(key==='f')pane().contentWindow.focusTerminal()
      else if(key==='u')doc().querySelector('#session.folded #toggle-session,#session:not(.folded) #tabs .active')?.focus()
      else if(!canvas())doc().getElementById('toggle-canvas').focus()
    }
    mark(key)
  }
  // Moving the outline never focuses a form or sends keys to xterm.
  const picker=node('dialog','')
  picker.id='focusPicker'
  picker.setAttribute('aria-label','Choose a panel')
  const ring=node('div','focusRing'),caption=node('strong',''),choices=node('div','focusChoices')
  caption.setAttribute('aria-live','polite')
  picker.append(ring,caption,choices,node('small','','Arrows or Tab to move · Enter to focus · Esc to cancel'))
  document.body.append(picker)
  let source,session,selected,stepped
  const order=()=>['h','f','u','d','o'].filter(visible)
  const names={h:'Workspaces',f:'Terminal',u:'Session Tabs',d:'Working Canvas',o:'Browser'}
  function outline(){
    const el=selected==='h'?document.querySelector('body>aside'):selected==='o'?$('surface'):
      doc().querySelector(({u:'#session',d:'#canvas',f:'main>section'})[selected])
    ring.hidden=!el||!visible(selected)
    if(ring.hidden)return
    const rect=el.getBoundingClientRect()
    const offset=el.ownerDocument===document?{left:0,top:0}:pane().getBoundingClientRect()
    Object.assign(ring.style,{left:rect.left+offset.left+'px',top:rect.top+offset.top+'px',
      width:rect.width+'px',height:rect.height+'px'})
  }
  function preview(key){
    selected=key
    caption.textContent=names[key]+(key==='o'&&!visible(key)?' · opens preview':'')
    for(const item of choices.children)item.setAttribute('aria-pressed',item.dataset.key===key)
    outline()
  }
  function cycle(by,from=selected){
    const list=order(),i=list.indexOf(from)
    return list[i<0?(by>0?0:list.length-1):(i+by+list.length)%list.length]
  }
  function step(key,shift){
    const right=[session.lastRight,'u','d'].find(k=>k&&visible(k))||(visible('o')?'o':null)
    let next
    if(key==='tab'||key==='['||key===']')next=cycle(key==='['||key==='tab'&&shift?-1:1)
    else if(key==='j')next='f'
    else if(key==='b')next='o'
    else if(key==='arrowup')next=selected==='u'&&stepped?'d':'u'
    else if(key==='arrowdown')next=selected==='d'&&stepped?'u':'d'
    else if(key==='arrowleft')next=stepped&&['u','d','o'].includes(selected)&&visible('f')?'f':'h'
    else if(key==='arrowright')next=stepped&&selected==='h'&&visible('f')?'f':right
    else return false
    if((!visible(next)&&key!=='b')||(next===selected&&stepped&&key.startsWith('arrow')))
      next=cycle(key==='arrowleft'||key==='arrowup'?-1:1)
    stepped=true
    preview(next)
    return true
  }
  function finish(key){
    if(!picker.open)return
    picker.close()
    placeBrowser()
    if(session!==currentPage||!layouts.available(true))return
    if(key)move(key,source)
    else layouts.refocus(source)
  }
  for(const [key,name] of Object.entries(names)){
    const item=button(name,()=>finish(key),name)
    item.dataset.key=key
    item.tabIndex=-1
    choices.append(item)
  }
  picker.oncancel=e=>{e.preventDefault();finish()}
  picker.onkeydown=e=>{
    if(e.isComposing||e.keyCode===composingKey||e.metaKey||e.altKey||e.ctrlKey)return
    const key=e.key.toLowerCase()
    if(key==='escape')finish()
    else if(key==='enter')finish(selected)
    else if(!step(key,e.shiftKey))return
    e.preventDefault()
    e.stopPropagation()
  }
  window.addEventListener('resize',()=>{if(picker.open)outline()})
  function chooseFocus(page=false){
    if(picker.open)return finish()
    if(!layouts.available(true)||$('layouts').open)return
    source=layouts.capture(page)
    if(page)command('focusDesk')
    session=currentPage
    stepped=false
    const start=page?'o':session.region
    for(const item of choices.children)item.disabled=item.dataset.key!=='o'&&!visible(item.dataset.key)
    picker.showModal()
    picker.focus()
    preview(order().includes(start)?start:visible('f')?'f':order()[0])
  }
  function canvasTab(by){
    if(!layouts.available()||$('layouts').open||!visible('d')||doc().getElementById('canvas').classList.contains('folded'))return
    if(currentPage.region!=='d')currentPage.returnTo={target:layouts.capture(false),key:currentPage.region}
    canvas(by<0?'previous':'next')
  }
  function back(){
    if(!currentPage||!layouts.available(true)||$('layouts').open)return false
    const previous=currentPage.returnTo
    delete currentPage.returnTo
    if(previous&&previous.target.field.deref()?.isConnected&&(!previous.key||visible(previous.key))){
      layouts.refocus(previous.target)
      mark(previous.key)
    }else if(visible('f')){
      pane().contentWindow.focusTerminal()
      mark('f')
    }else $('layoutButton').focus()
    return true
  }
  // WebKit's default tab order crosses iframe boundaries and ends up in
  // xterm. Keep native dialogs and preview pages in charge of their fields.
  function localTab(e,root,selector){
    if(e.defaultPrevented||e.key!=='Tab'||e.altKey||e.ctrlKey||e.metaKey||e.isComposing||e.keyCode===composingKey)return
    const items=[...root.querySelectorAll(selector)].filter(el=>el.tabIndex>=0&&!el.disabled&&
      el.getClientRects().length&&el.ownerDocument.defaultView.getComputedStyle(el).visibility==='visible')
    if(!items.length)return
    const i=items.indexOf(e.target)
    const next=i<0?(e.shiftKey?items.length-1:0):(i+(e.shiftKey?-1:1)+items.length)%items.length
    e.preventDefault()
    items[next].focus()
  }
  document.addEventListener('keydown',e=>{
    if(e.key!=='Tab'||document.querySelector('dialog[open]')||!$('fleet').hidden)return
    const root=e.target.closest('body>aside,body>main')||document.querySelector('body>main')
    localTab(e,root,'button,input,textarea,select,summary')
  })
  const groups=$('groups')
  groups.addEventListener('focusin',()=>mark('h'))
  groups.addEventListener('keydown',e=>{
    if(e.isComposing||e.keyCode===composingKey||e.altKey||e.metaKey||e.shiftKey)return
    const rows=[...groups.querySelectorAll('.row .grow,button.session')]
    const i=rows.indexOf(e.target)
    if(i<0)return
    const key=e.key.toLowerCase()
    if(key==='escape')back()
    else if(key==='arrowdown'||(e.ctrlKey&&key==='n'))rows[(i+1)%rows.length].focus()
    else if(key==='arrowup'||(e.ctrlKey&&key==='p'))rows[(i-1+rows.length)%rows.length].focus()
    else if(key==='arrowleft'||key==='arrowright'){
      const index=[...groups.children].indexOf(e.target.closest('.group'))
      const id=model.groups[index].id
      if(key==='arrowleft')folded.add(id);else folded.delete(id)
      paint()
      groups.children[index].querySelector('.row .grow').focus()
    }else if(key==='enter'&&e.target.matches('.row .grow')){
      e.target.click()
      groups.querySelector('.active')?.focus()
    }else return
    e.preventDefault()
  })
  const shortcuts=$('keyboardHelp')
  function showHelp(page=false){
    if(currentPage?.inspect||document.querySelector('dialog[open]')||doc()?.querySelector('dialog[open]'))return
    const previous=currentPage
    const target=previous&&layouts.capture(page)
    if(page)command('focusDesk')
    shortcuts.addEventListener('close',()=>{
      placeBrowser()
      if(target&&currentPage===previous)layouts.refocus(target)
    },{once:true})
    shortcuts.showModal()
  }
  $('closeHelp').onclick=()=>shortcuts.close()
  $('focusButton').onmousedown=$('helpButton').onmousedown=e=>e.preventDefault()
  $('focusButton').onclick=()=>chooseFocus()
  $('helpButton').onclick=()=>showHelp()
  $('address').addEventListener('focus',()=>mark('o'))
  $('layoutButton').addEventListener('focus',()=>mark('home'))
  mark('home')
  return {commands,move,chooseFocus,mark,canvas,canvasTab,back,localTab,showHelp,composingKey}
})()
