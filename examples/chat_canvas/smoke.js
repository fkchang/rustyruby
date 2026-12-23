(async()=>{
  const buttons=all(page,'.sw-tab-trigger')
  let diagrams=0
  for(const button of buttons){
    button.click()
    for(let i=0;i<100 && !page.querySelector('.sw-tab-panel:not([hidden]) svg, .sw-tab-panel:not([hidden]) canvas');i++)
      await new Promise(resolve=>setTimeout(resolve,100))
    if(page.querySelector('.sw-tab-panel:not([hidden]) .sw-mermaid__diagram svg'))diagrams++
  }
  const field=page.querySelector('[data-key=amount]')
  if(field && page.querySelector('.sw-button')?.textContent==='Calculate'){
    field.value='17'
    page.querySelector('.sw-button').click()
    for(let i=0;i<100 && !page.textContent.includes('Total: 34');i++)
      await new Promise(resolve=>setTimeout(resolve,100))
    if(!page.textContent.includes('Total: 34')||page.querySelector('[data-key=amount]').value!=='17')diagrams=0
  }
  page.querySelector('.sw-tab-trigger')?.click()
  parent.postMessage(diagrams>=2?'passed':'failed','*')
})()
