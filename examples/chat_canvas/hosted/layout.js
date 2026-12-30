'use strict'
// Trusted desk and pane chrome only. Never install key handlers in previews,
// generated canvas documents or the terminal.
const layouts=(()=>{
  const fuzzyPenalty=1000
  const commands=[
    {key:'a',name:'All panels',aliases:'default split show everything'},
    {key:'b',name:'Browser maximized',aliases:'preview web page fullscreen'},
    {key:'l',name:'Both right panels only',aliases:'left hidden hide chat'},
    {key:'c',name:'Chat only',aliases:'terminal console hide right'},
    {key:'s',name:'Session Tabs maximized',aliases:'decisions questions activity'},
    {key:'w',name:'Working canvas maximized',aliases:'artifacts documents diagrams'},
    {key:'g',name:'Toggle workspace sidebar',aliases:'groups left panel list navigation show hide'},
    {key:'t',name:'Toggle right sidebar',aliases:'session tabs and working canvas together streamweaver show hide'},
    ...panelNavigation.commands,
    {key:'r',name:'Restore previous layout',aliases:'back undo reset return'}
  ]
  const dialog=$('layouts'), input=$('layoutSearch'), list=$('layoutRows')
  const frame=()=>panes.get(active)
  let origin, owner, matches=[], index=0
  function available(focusOnly=false){
    return currentPage&&currentPage.key===chosenTab()?.run&&(focusOnly||chosenTab().kind!=='shell')&&
      !model.review&&!pending&&$('fleet').hidden&&!currentPage.inspect&&frame()?.panelLayout&&
      !document.querySelector('dialog[open]:not(#layouts)')&&!frame().contentDocument.querySelector('dialog[open]')
  }
  function capture(page){
    const pane=frame(), outer=document.activeElement
    const field=(outer===pane?pane.contentDocument.activeElement:outer)||document.body
    // A parked pane can be evicted. Avoid retaining its whole document.
    return {page,field:new WeakRef(field),terminal:!!field.closest('#terminal')}
  }
  function refocus(target){
    if(target.page&&currentPage.open&&currentPage.url)return command('focusPage')
    const field=target.field.deref()
    if(field?.matches('#canvas iframe')&&field.isConnected&&panelNavigation.canvas('resume'))return
    if(field?.isConnected&&field!==document.body&&field.getClientRects().length){
      if(field.ownerDocument!==document)frame().contentWindow.focus()
      field.focus({preventScroll:true})
    }else if(target.terminal)frame().contentWindow.focusTerminal()
    else $('layoutButton').focus()
  }
  function apply(key,target){
    const p=currentPage, pane=frame()
    if(panelNavigation.commands.some(item=>item.key===key)){
      placeBrowser()
      return panelNavigation.move(key,target)
    }
    if(key==='r'){
      const before=p.layout
      if(!before)return refocus(target)
      delete p.layout
      p.open=before.open
      p.focus=before.focus
      pane.panelLayout.apply(null,before.panels)
      updateBrowser()
      return refocus(before.target)
    }
    p.layout??={panels:structuredClone(pane.panelLayout.snapshot()),open:p.open,focus:p.focus,target}
    if(key==='g'){
      p.layout.compact=!document.body.classList.contains('compact')
      sync()
      placeBrowser()
      return refocus(target)
    }
    if(key==='t'){
      // The pair shares one visibility flag. Leave the divider and folds alone.
      const hidden=!p.open&&!pane.contentDocument.body.classList.contains('only-chat')
      p.layout.rightHidden=hidden
      p.open=p.focus=false
      pane.panelLayout.setRightHidden(hidden)
      updateBrowser()
      return refocus(target)
    }
    delete p.layout.rightHidden
    p.layout.key=key
    p.layout.compact=key==='b'?undefined:key!=='a'
    p.open=p.focus=key==='b'
    pane.panelLayout.apply(key,p.layout.panels)
    updateBrowser()
    if(p.open){
      if(p.url)command('focusPage')
      else $('address').focus()
    }else if(key==='a'||key==='c')pane.contentWindow.focusTerminal()
    else pane.contentDocument.getElementById(key==='w'?'expand':'expand-session').focus()
  }
  function finish(key){
    const valid=owner===currentPage&&available()
    dialog.close()
    if(!valid)return
    if(!key||(key==='r'&&!currentPage.layout))placeBrowser()
    if(key)apply(key,origin)
    else refocus(origin)
  }
  function highlight(next){
    if(!matches.length)return
    index=(next+matches.length)%matches.length
    for(const [i,row] of [...list.children].entries()){
      row.classList.toggle('selected',i===index)
      row.setAttribute('aria-selected',i===index)
    }
    input.setAttribute('aria-activedescendant',list.children[index].id)
    list.children[index].scrollIntoView({block:'nearest'})
  }
  // As in session search, contiguous words win, then subsequences with fewer gaps.
  function cost(word,text){
    if(text.includes(word))return 0
    let pos=0,gaps=0
    for(const letter of text){
      if(word[pos]===letter)pos++
      else if(pos)gaps++
      if(pos===word.length)return fuzzyPenalty+gaps
    }
    return Infinity
  }
  function filter(){
    const words=input.value.trim().toLowerCase().split(/\s+/)
    const ranked=commands.map(item=>{
      const text=item.name.toLowerCase()+' '+item.aliases
      const score=words.reduce((sum,word)=>sum+cost(word,text),0)
      const first=words.length===1&&text.startsWith(words[0])
      return {item,score:words.length===1&&item.key===words[0]?-2:first?-1:score}
    })
    matches=ranked.filter(row=>Number.isFinite(row.score)).sort((a,b)=>a.score-b.score).map(row=>row.item)
    list.replaceChildren()
    input.removeAttribute('aria-activedescendant')
    for(const [i,item] of matches.entries()){
      const row=button(item.name,()=>finish(item.key))
      row.id='layout-'+item.key
      row.setAttribute('role','option')
      row.append(node('kbd','',item.hint||'Ctrl-'+item.key.toUpperCase()))
      row.onfocus=()=>highlight(i)
      list.append(row)
    }
    if(!matches.length)list.textContent='No matching layouts'
    highlight(0)
  }
  function open(key='',page=false){
    if(dialog.open||!available()||(key&&!commands.some(item=>item.key===key)))return false
    owner=currentPage
    origin=capture(page)
    if(page)command('focusDesk')
    if(key)apply(key,origin)
    else{
      input.value=''
      dialog.showModal()
      input.focus()
      filter()
    }
    return true
  }
  dialog.oncancel=e=>{e.preventDefault();finish()}
  $('layoutCancel').onclick=()=>finish()
  input.oninput=filter
  dialog.onkeydown=e=>{
    if(e.isComposing||e.keyCode===panelNavigation.composingKey||e.metaKey||e.altKey||e.shiftKey)return
    const key=e.key.toLowerCase()
    if(e.repeat&&e.ctrlKey&&key==='x'){e.preventDefault();return}
    const direct=e.ctrlKey&&commands.find(item=>item.key===key)
    if(!e.ctrlKey&&!input.value&&key==='arrowleft')finish('h')
    else if(!e.ctrlKey&&!input.value&&key==='arrowright')finish('i')
    else if(direct)finish(key)
    else if(key==='escape')finish()
    else if(key==='arrowdown'||(e.ctrlKey&&key==='n'))highlight(index+1)
    else if(key==='arrowup'||(e.ctrlKey&&key==='p'))highlight(index-1)
    else if(key==='enter'&&e.target===input){
      if(matches.length)finish(matches[index].key)
    }else return
    e.preventDefault()
  }
  function shortcut(e){
    if(e.defaultPrevented||e.isComposing||e.keyCode===panelNavigation.composingKey||e.metaKey||e.altKey||e.shiftKey||
       e.target.isContentEditable||e.target.closest?.('#terminal,input,select,textarea,dialog,[contenteditable]'))return
    if(e.ctrlKey&&e.key.toLowerCase()==='x'&&open())e.preventDefault()
    if(!e.ctrlKey&&e.key==='Escape'&&currentPage?.layout&&open('r'))e.preventDefault()
  }
  function bind(pane,run){
    pane.contentDocument.addEventListener('keydown',shortcut)
    pane.chooseLayout=key=>{if(frame()===pane)open(key)}
    const state=previews.get(run)?.layout
    if(state?.key)pane.panelLayout?.apply(state.key,state.panels)
    if(state?.rightHidden!==undefined)pane.panelLayout?.setRightHidden(state.rightHidden)
  }
  function sync(){
    if(dialog.open&&(owner!==currentPage||!available()))dialog.close()
    if($('focusPicker').open&&!currentPage)$('focusPicker').close()
    $('focusButton').disabled=!currentPage||!frame()?.panelLayout
    $('layoutButton').disabled=!currentPage||chosenTab()?.kind==='shell'||!frame()?.panelLayout
    const state=currentPage?.layout
    const compact=state?.compact??(document.body.classList.contains('pageFocus')||model.preferences.compact)
    document.body.classList.toggle('compact',!!compact)
    $('toggle').setAttribute('aria-expanded',!compact)
    const rightHidden=state?.rightHidden??(state?.key?state.key==='c':model.preferences.rightHidden)
    $('right').setAttribute('aria-expanded',!currentPage?.open&&!rightHidden)
  }
  document.addEventListener('keydown',shortcut)
  $('layoutButton').onmousedown=e=>e.preventDefault()
  $('layoutButton').onclick=()=>open()
  const layoutsOnly=commands.filter(item=>!item.hint)
  for(const item of layoutsOnly)$('layoutHelp').append(node('dt','','Ctrl-'+item.key.toUpperCase()),node('dd','',item.name))
  bridge?.postMessage({op:'layouts',items:layoutsOnly.map(({key,name})=>({key,name}))})
  return {open,bind,sync,capture,refocus,available}
})()
