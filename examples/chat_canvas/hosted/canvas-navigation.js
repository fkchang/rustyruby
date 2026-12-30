'use strict'
// The sandboxed view owns its tab strips and controls. The parent can
// request a navigation action, but never supplies selectors or script.
function bindCanvasKeys(page,draw){
  const composingKey=229
  let lastControl,submitLabel
  function hydrate(active){
    let group=0
    for(const tabs of all(page,'.sw-tabs')){
      const buttons=all(tabs,':scope > .sw-tabs-list > button')
      const panels=all(tabs,':scope > .sw-tab-panel')
      const strip=tabs.querySelector(':scope > .sw-tabs-list')
      if(!strip||!buttons.length)continue
      strip.setAttribute('role','tablist')
      panels.forEach(panel=>panel.setAttribute('role','tabpanel'))
      function activate(n){
        panels.forEach((p,i)=>p.hidden=i!==n)
        buttons.forEach((b,i)=>{
          b.classList.toggle('sw-tab-active',n===i)
          b.setAttribute('role','tab')
          b.setAttribute('aria-selected',n===i)
          b.tabIndex=n===i?0:-1
        })
      }
      buttons.forEach((b,i)=>b.onclick=()=>{
        activate(i)
        if(document.activeElement.closest('.sw-tabs-list')===strip)b.focus()
        draw()
      })
      const index=active[group++]
      activate(buttons[index]?index:0)
    }
  }
  const visibleControls=()=>all(page,'button,input,select,textarea,[tabindex]').filter(el=>
    el.getClientRects().length&&!el.disabled&&el.tabIndex>=0)
  function activeTab(){
    const group=lastControl?.closest('.sw-tabs')
    const current=group?.querySelector(':scope > .sw-tabs-list > .sw-tab-active')
    if(current?.getClientRects().length)return current
    return visibleControls().find(el=>el.matches('.sw-tab-active'))
  }
  function changeTab(tab,by){
    const list=all(tab.parentElement,':scope > .sw-tab-trigger')
    const next=list[(list.indexOf(tab)+by+list.length)%list.length]
    next.click()
    next.focus()
  }
  document.addEventListener('focusin',e=>{
    if(!page.contains(e.target))return
    lastControl=e.target
    parent.postMessage({type:'canvas-focused'},'*')
  })
  window.addEventListener('message',e=>{
    if(e.source!==parent||e.data?.type!=='navigate')return
    const {action}=e.data,tab=activeTab()
    if(!['enter','resume','applied','next','previous'].includes(action))return
    if(action==='next'||action==='previous'){
      if(tab)changeTab(tab,action==='next'?1:-1)
      return
    }
    const items=visibleControls()
    if(action==='resume'&&items.includes(lastControl))return lastControl.focus()
    if(action==='applied'){
      const submit=items.find(el=>el.matches('.sw-button')&&el.textContent===submitLabel)
      if(submit)return submit.focus()
    }
    page.tabIndex=-1
    ;(tab||items[0]||page).focus()
  })
  document.addEventListener('keydown',e=>{
    if(e.defaultPrevented||e.isComposing||e.keyCode===composingKey||e.ctrlKey||e.altKey||e.metaKey)return
    if(e.key==='Escape'&&!e.target.matches('select')){
      e.preventDefault()
      parent.postMessage({type:'canvas-exit'},'*')
    }
    if(e.key==='Tab'&&parent!==window){
      const items=visibleControls()
      const i=items.indexOf(e.target===document.body?activeTab():e.target)
      if(!items.length)return
      e.preventDefault()
      const next=i<0?(e.shiftKey?items.length-1:0):(i+(e.shiftKey?-1:1)+items.length)%items.length
      items[next].focus()
      return
    }
    const tab=e.target===document.body?activeTab():e.target
    if(!tab?.matches('.sw-tab-trigger'))return
    const step={ArrowLeft:-1,ArrowRight:1}[e.key]
    if(step){e.preventDefault();changeTab(tab,step)}
  })
  function submitting(button){
    lastControl=button
    submitLabel=button.textContent
  }
  function shouldRestore(){
    return lastControl?.matches('.sw-button')&&!page.contains(document.activeElement)
  }
  return {hydrate,submitting,shouldRestore}
}
