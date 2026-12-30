'use strict'
// Only the same-origin hosted pane can reach the desk. Generated canvases
// are opaque frames and receive a fixed navigation message from this pane.
function bindPaneNavigation(term){
  window.focusTerminal=()=>{window.focus();term.focus()}
  if(parent===window||!parent.panelNavigation)return
  const nav=parent.panelNavigation
  // Defer to make this pane the sender even when called from the desk.
  window.navigateCanvas=action=>setTimeout(()=>{
    if(isActive()&&document.activeElement===frame)frame.contentWindow.postMessage({type:'navigate',action},'*')
  },0)
  const isActive=()=>!window.frameElement.hidden&&!parent.document.querySelector('dialog[open]')
  let last,sessionField
  const mark=key=>{last=key;if(isActive())nav.mark(key)}
  document.addEventListener('focusin',e=>{
    if(e.target.closest('#terminal'))mark('f')
    if(e.target.closest('#session')){sessionField=e.target;mark('u')}
    if(e.target.closest('#canvas'))mark('d')
  })
  window.addEventListener('message',e=>{
    if(e.source!==frame.contentWindow||e.origin!=='null'||!isActive())return
    if(document.activeElement!==frame||parent.document.activeElement!==window.frameElement)return
    if(e.data?.type==='canvas-focused')mark('d')
    if(e.data?.type==='canvas-applied')window.navigateCanvas('applied')
    if(e.data?.type==='canvas-exit')nav.back()
  })
  window.restorePaneFocus=()=>{
    if(!isActive())return
    if(last==='d'&&frame.getClientRects().length)return nav.canvas('resume')
    if(last==='u'&&$('tabs').getClientRects().length){
      const target=sessionField?.isConnected?sessionField:$('tabs').querySelector('.active')
      if(target?.getClientRects().length)return target.focus()
    }
    if($('terminal').getClientRects().length)window.focusTerminal()
  }
  document.addEventListener('keydown',e=>{
    if(e.key!=='Tab'||e.target.closest('#terminal,dialog')||document.querySelector('dialog[open]'))return
    const root=e.target.closest('#session,#canvas')
    if(root)nav.localTab(e,root,'button,input:checked,textarea,select,summary')
    else if(!e.ctrlKey&&!e.metaKey&&!e.altKey&&!e.isComposing){
      e.preventDefault()
      parent.document.getElementById('layoutButton').focus()
    }
  })
  const buttons=()=>[...$('tabs').querySelectorAll('button')]
  function prepare(){
    $('tabs').setAttribute('role','tablist')
    for(const b of buttons()){
      const on=b.classList.contains('active')
      b.tabIndex=on?0:-1
      b.setAttribute('role','tab')
      b.setAttribute('aria-selected',on)
    }
  }
  new MutationObserver(prepare).observe($('tabs'),{childList:true})
  prepare()
  $('tabs').addEventListener('click',e=>{
    if(e.target.matches('button'))$('tabs').querySelector('.active')?.focus()
  })
  document.addEventListener('keydown',e=>{
    if(e.isComposing||e.keyCode===nav.composingKey||e.ctrlKey||e.metaKey||e.altKey||e.shiftKey||document.querySelector('dialog[open]'))return
    if(e.key==='Escape'&&e.target.closest('#tabs,#detail')&&!e.target.matches('select')){
      if(nav.back())e.preventDefault()
    }
    if(!e.target.closest('#tabs'))return
    const all=buttons(),i=all.indexOf(e.target)
    const n={ArrowLeft:i-1,ArrowRight:i+1,Home:0,End:all.length-1}[e.key]
    if(n!==undefined){e.preventDefault();all[(n+all.length)%all.length].click()}
    if(e.key==='ArrowDown'){
      e.preventDefault()
      const detail=$('detail')
      detail.tabIndex=-1
      ;(detail.querySelector('input:checked,textarea,select')||detail).focus()
    }
  })
}
