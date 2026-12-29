// Injected at document start in a private WKContentWorld. All DOM text is
// untrusted. Adapted from StreamWeaver's sw-canvas-notes.js snapshot and
// breadcrumbFor (MIT, Forrest Chang). No page listeners can submit a note.
(()=>{
  const pipe=window.webkit.messageHandlers.elementPicked
  let inspecting=false, outline
  const short=(s,n)=>Array.from((s||'').replace(/\s+/g,' ').trim()).slice(0,n).join('')
  function breadcrumbFor(el){
    const stack=[]
    for(const h of document.querySelectorAll('h1,h2,h3,h4,h5,h6')){
      if(h!==el&&!(h.compareDocumentPosition(el)&Node.DOCUMENT_POSITION_FOLLOWING)&&!h.contains(el))continue
      const level=+h.tagName[1]
      while(stack.length&&stack.at(-1).level>=level)stack.pop()
      stack.push({level,text:short(h.innerText,80)})
    }
    return short(stack.map(s=>s.text).join(' > '),200)
  }
  function selector(el){
    const path=[]
    for(let node=el;node&&path.length<6;node=node.parentElement){
      if(node.id){path.unshift('#'+CSS.escape(node.id));break}
      const i=Array.from(node.parentElement?.children||[]).indexOf(node)
      path.unshift(node.localName+(i<0?'':':nth-child('+(i+1)+')'))
    }
    return short(path.join(' > '),240)
  }
  function snapshot(el){
    const rect=el.getBoundingClientRect(),style=getComputedStyle(el)
    const rectNumbers=[rect.x,rect.y,rect.width,rect.height].map(Math.round)
    const css=['display','font','color','background-color','padding','margin','gap','align-items']
      .map(k=>k+': '+style.getPropertyValue(k)).join('; ')
    const text=el.closest('input,select,textarea,[contenteditable]')?'':el.innerText
    const parent=el.parentElement
    return {tag:short(el.localName,40),selector:selector(el),element_text:short(text,120),
      label:short(el.getAttribute('aria-label')||el.getAttribute('alt'),120),
      breadcrumb:breadcrumbFor(el),context:short(parent?[parent.localName,parent.id,...parent.classList].join(' '):'',120),
      rect:rectNumbers,box:rectNumbers.join(', '),viewport:innerWidth+' × '+innerHeight,css:short(css,320),
      sensitive:!!el.closest('input,textarea,select,[contenteditable]')||!!el.querySelector('input,textarea,select,[contenteditable]')}
  }
  function clear(){outline?.remove();outline=null}
  window.setInspection=on=>{inspecting=on;clear()}
  addEventListener('pointermove',event=>{
    if(!inspecting||!event.isTrusted||!(event.target instanceof Element))return
    if(!outline){
      outline=document.createElement('div')
      outline.style.cssText='position:fixed;pointer-events:none;z-index:2147483647;outline:2px solid #087aff;background:#087aff22;box-sizing:border-box'
      document.documentElement.append(outline)
    }
    const r=event.target.getBoundingClientRect()
    Object.assign(outline.style,{left:r.x+'px',top:r.y+'px',width:r.width+'px',height:r.height+'px'})
  },true)
  for(const kind of ['pointerdown','mousedown','mouseup','pointerup','click','auxclick','contextmenu']){
    addEventListener(kind,event=>{
      if(!inspecting||!event.isTrusted)return
      event.preventDefault()
      event.stopImmediatePropagation()
      if(kind!=='click'||!(event.target instanceof Element))return
      clear()
      pipe.postMessage(snapshot(event.target))
      inspecting=false
    },true)
  }
  addEventListener('keydown',event=>{
    if(inspecting&&event.isTrusted&&event.key==='Escape'){
      window.setInspection(false);pipe.postMessage({cancel:true});event.stopImmediatePropagation()
    }
  },true)
  let last=''
  function report(){
    if(document.hidden)return
    const key=JSON.stringify([location.href,scrollX,scrollY])
    if(key===last)return
    last=key
    pipe.postMessage({position:[scrollX,scrollY]})
  }
  setInterval(report,500)
})()
