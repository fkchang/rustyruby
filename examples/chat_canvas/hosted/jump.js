'use strict'
// Jump is a separate overlay. Changing the highlighted row never activates
// a terminal. Ignore responses to older queries, including a pending Enter.
const picker=$('picker'),query=$('query')
let found=[],cursor=0,searchNumber=0,requestedOpen=false
function preview(index){
  if(!found.length)return
  cursor=(index+found.length)%found.length
  const items=$('choices').children
  for(let i=0;i<items.length;i++){
    items[i].classList.toggle('selected',i===cursor)
    items[i].setAttribute('aria-selected',i===cursor)
  }
  items[cursor].scrollIntoView({block:'nearest'})
  const row=found[cursor]
  $('peek').replaceChildren(node('div','',row.preview))
  $('peek').scrollTop=0
  if(row.history){
    $('peek').prepend(node('strong','','History · '+new Date(row.closed*1000).toLocaleString()+'\n'+row.tags.join(' · ')+'\n\n'))
    $('peek').append(node('p','','Return to review · No agent starts'))
  }
  if(row.artifacts.length)$('peek').append(node('p','','Canvases · '+row.artifacts.join(', ')))
  if(row.advice){
    const hint=node('div','')
    hint.id='suggestion'
    hint.append(node('strong','','Guidance · '+row.advice.source))
    for(const [k,v] of Object.entries(row.advice))if(k!=='source')hint.append(node('div','',k.replace('_',' ')+' · '+v))
    $('peek').append(hint)
  }
}
function jumpTo(index){
  if(!found[index])return
  if(found[index].history){
    picker.close()
    change({action:'review',id:found[index].id})
    return
  }
  const tab=model.tabs.find(t=>t.id===found[index].id)
  if(tab){picker.close();select(tab,!!tab.reason)}
}
async function search(){
  const number=++searchNumber
  requestedOpen=false
  found=[]
  $('matches').textContent='Searching…'
  $('choices').replaceChildren()
  $('peek').replaceChildren()
  try{
    const response=await fetch('/jump',{method:'POST',headers,body:JSON.stringify({q:query.value,scope:$('scope').value})})
    if(!response.ok)throw Error()
    const rows=await response.json()
    if(number!==searchNumber || !picker.open)return
    found=rows
    for(const [i,row] of rows.entries()){
      const item=button('',()=>jumpTo(i),(row.history?'Review in History · ':'Switch to session · ')+row.path)
      item.setAttribute('role','option')
      const label=node('span','cut',row.name)
      label.prepend(node('span','dot '+(row.history?'ended':row.needs?'attention':row.status==='Ready'?'':'working')))
      item.append(label,node('small','cut',[row.group,row.effort==='-'?null:row.effort,row.status,row.history?new Date(row.closed*1000).toLocaleDateString():row.address].filter(Boolean).join(' · ')))
      item.onfocus=()=>preview(i)
      $('choices').append(item)
    }
    const archived=rows.filter(row=>row.history).length
    $('matches').textContent=rows.length+' matches · '+(archived?archived+' in History':rows.filter(row=>row.needs).length+' need you')
    if(!rows.length)$('peek').textContent='No matching sessions. Try a shorter query or All fields.'
    else preview(0)
    if(requestedOpen)jumpTo(0)
  }catch(e){if(number===searchNumber)$('matches').textContent='Search unavailable. Use the sidebar.'}
}
$('jump').onclick=()=>openPicker('default')
function openPicker(scope){
  if($('editor').open||$('settings').open||$('closing').open)return
  if(!picker.open){
    query.value='';$('scope').value=scope
    openDialog(picker)
    search()
  }
  query.focus()
}
$('dismiss').onclick=()=>picker.close()
query.oninput=search
$('scope').onchange=()=>{query.focus();search()}
document.addEventListener('keydown',e=>{
  if(e.metaKey&&e.key.toLowerCase()==='k'){e.preventDefault();$('jump').click()}
})
picker.onkeydown=e=>{
  const key=e.key.toLowerCase()
  if(e.ctrlKey&&['e','s','d'].includes(key)){
    e.preventDefault()
    $('scope').value={e:'effort',s:'all',d:'default'}[key]
    query.focus();search()
  }else if(e.target===query){
    if(key==='arrowdown'||(e.ctrlKey&&key==='n')){e.preventDefault();preview(cursor+1)}
    if(key==='arrowup'||(e.ctrlKey&&key==='p')){e.preventDefault();preview(cursor-1)}
    if(key==='enter'&&!e.isComposing){
      e.preventDefault()
      if(found.length)jumpTo(cursor);else requestedOpen=true
    }
    if(key==='escape'){e.preventDefault();picker.close()}
  }
}

poll()
