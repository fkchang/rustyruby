;(async()=>{
  const buttons=all(page,'.sw-tab-trigger')
  let diagrams=0
  for(const button of buttons){
    button.click()
    for(let i=0;i<100 && !page.querySelector('.sw-tab-panel:not([hidden]) svg, .sw-tab-panel:not([hidden]) canvas');i++)
      await new Promise(resolve=>setTimeout(resolve,100))
    if(page.querySelector('.sw-tab-panel:not([hidden]) .sw-mermaid__diagram svg'))diagrams++
  }
  // From the last tab, wrap in both directions and return to the form.
  const arrow=(el,key)=>el.dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true,cancelable:true}))
  arrow(buttons.at(-1),'ArrowRight')
  if(buttons[0].getAttribute('aria-selected')!=='true')diagrams=0
  arrow(buttons[0],'ArrowLeft')
  if(buttons.at(-1).getAttribute('aria-selected')!=='true')diagrams=0
  const field=page.querySelector('[data-key=amount]')
  if(field && page.querySelector('.sw-button')?.textContent==='Calculate'){
    arrow(field,'ArrowRight')
    if(field.closest('.sw-tab-panel').hidden)diagrams=0
    field.value='17'
    page.querySelector('.sw-button').click()
    for(let i=0;i<100 && !page.textContent.includes('Total: 34');i++)
      await new Promise(resolve=>setTimeout(resolve,100))
    if(!page.textContent.includes('Total: 34')||page.querySelector('[data-key=amount]').value!=='17')diagrams=0
  }
  page.querySelector('.sw-tab-trigger')?.click()
  parent.postMessage(diagrams>=2?'passed':'failed','*')
})()
