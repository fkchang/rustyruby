// The page's side of the native terminal in webkit/terminal.m. It keeps the view
// over #terminal and carries output, settings and input.
'use strict'
;(()=>{
  const host=window.webkit.messageHandlers.terminal
  // For themes that name no palette.
  const palette={black:'#2e3436',red:'#cc0000',green:'#4e9a06',yellow:'#c4a000',blue:'#3465a4',magenta:'#75507b',cyan:'#06989a',white:'#d3d7cf',
    brightBlack:'#555753',brightRed:'#ef2929',brightGreen:'#8ae234',brightYellow:'#fce94f',brightBlue:'#729fcf',brightMagenta:'#ad7fa8',brightCyan:'#34e2e2',brightWhite:'#eeeeec'}
  const post=message=>host.postMessage(message)
  window.NativeTerminal=class{
    cols=80
    rows=24
    #place=''
    #placed=null
    #waiting=null
    // Input arrives as base64, which is also what the server takes.
    constructor(element,settings,{input,resized}){
      this.element=element
      this.settings=settings
      this.resized=resized
      window.nativeTerminal=input
      this.picture=document.createElement('canvas')
      this.picture.style.cssText='display:block;width:100%;height:100%'
      element.append(this.picture)
      this.#configure('open')
      this.place()
      new ResizeObserver(()=>this.place()).observe(element)
      // The view floats above the page, so follow anything that moves or covers it.
      const watch=new MutationObserver(()=>this.place())
      for(const doc of [document,parent.document])watch.observe(doc.documentElement,{subtree:true,attributeFilter:['open','hidden','class','style']})
      const timer=setInterval(()=>this.place(),250)
      window.addEventListener('pagehide',()=>{clearInterval(timer);watch.disconnect();post({op:'close'})})
    }
    change(settings){Object.assign(this.settings,settings);this.#configure('options')}
    #configure(op){post({op,options:{...this.settings,theme:{...palette,...this.settings.theme}}}).then(grid=>this.#grid(grid))}
    write(data){this.#refresh();return post({op:'write',data})}
    paste(text){post({op:'paste',text})}
    focus(){this.place().then(()=>post({op:'focus'}))}
    #grid({cols,rows}){
      if(cols===this.cols&&rows===this.rows)return
      this.cols=cols;this.rows=rows
      this.resized(cols,rows)
    }
    // True when nothing in either document is drawn over the terminal.
    #uncovered(box,outer){
      const clear=(doc,el,x,y)=>{const top=doc.elementFromPoint(x,y);return !top||top.contains(el)||el.contains(top)}
      return [[.5,.5],[.02,.02],[.98,.02],[.02,.98],[.98,.98]].every(([fx,fy])=>{
        const x=box.x+box.width*fx,y=box.y+box.height*fy
        return clear(document,this.element,x,y)&&clear(parent.document,frameElement,x+outer.x,y+outer.y)
      })
    }
    // Resolves once cols and rows match the newest position.
    place(){
      const box=this.element.getBoundingClientRect(),outer=frameElement.getBoundingClientRect()
      const shown=!frameElement.hidden&&box.width>50&&box.height>0
      const visible=shown&&this.#uncovered(box,outer)
      const next=JSON.stringify([box.x+outer.x,box.y+outer.y,box.width,box.height,visible])
      if(next===this.#place)return this.#placed
      this.#place=next
      return this.#placed=this.#move(next,box,outer,shown,visible)
    }
    async #move(next,box,outer,shown,visible){
      // Leave a picture behind before the view makes way for a dialog.
      if(shown&&!visible)await this.#paint(await post({op:'picture'}))
      if(next!==this.#place)return this.#placed
      this.#grid(await post({op:'place',x:box.x+outer.x,y:box.y+outer.y,width:box.width,height:box.height,visible}))
      // Typing goes to a dialog while it covers the terminal, then comes back.
      const idle=[document.body,frameElement,parent.document.body]
      if(visible&&this.covered&&idle.includes(document.activeElement)&&idle.includes(parent.document.activeElement))post({op:'focus'})
      this.covered=shown&&!visible
    }
    // New output keeps the picture behind a dialog current. Fleet leaves nothing to see.
    #refresh(){
      const dialog=()=>this.covered&&[document,parent.document].some(doc=>doc.querySelector('dialog[open]'))
      if(this.#waiting||!dialog())return
      this.#waiting=setTimeout(async()=>{
        if(dialog())await this.#paint(await post({op:'picture'}))
        this.#waiting=null
      },250)
    }
    async #paint(data){
      // A session that starts behind a dialog has nothing to show yet.
      if(!data)return
      const image=await createImageBitmap(new Blob([Uint8Array.from(atob(data),c=>c.charCodeAt(0))],{type:'image/png'}))
      this.picture.width=image.width;this.picture.height=image.height
      this.picture.getContext('2d').drawImage(image,0,0)
    }
  }
})()
