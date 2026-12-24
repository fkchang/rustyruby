'use strict'

const folderPicker=window.webkit?.messageHandlers?.chooseFolder
$('chooseFolder').hidden=!folderPicker
$('chooseFolder').onclick=async()=>{
  const editor=$('editor'), path=$('path'), button=$('chooseFolder')
  if(!editor.open||mode!=='create'||button.disabled)return
  button.disabled=true
  let cancelled=false
  const onClose=()=>{cancelled=true}
  editor.addEventListener('close',onClose)
  try{
    const folder=await folderPicker.postMessage(path.value)
    if(!folder||cancelled||!editor.open||mode!=='create')return
    path.value=folder
    path.scrollLeft=path.scrollWidth
    $('problem').textContent=''
  }catch{
    if(!cancelled)$('problem').textContent='Could not open the folder picker. Enter the path instead.'
  }finally{
    editor.removeEventListener('close',onClose)
    button.disabled=false
  }
}

function closeControl(tab, rail){
  const wrap=node('div',rail?'tab-wrap rail-tab':'tab-wrap')
  const close=button('×',()=>askClose([tab]),'Close '+title(tab))
  close.className='tab-close'
  close.setAttribute('aria-label',close.title)
  wrap.append(sessionButton(tab,rail),close)
  return wrap
}

function askClose(tabs,group){
  if(!tabs.length||pending)return
  const dialog=$('closing')
  const caution=tabs.some(t=>t.protected)
  $('closeTitle').textContent=group?'Close workspace “'+group.name+'”?':'Close “'+title(tabs[0])+'”?'
  $('stopList').replaceChildren(...tabs.map(tab=>{
    const line=node('div','stop-row')
    line.append(node('strong','cut',title(tab)),node('small','',provider(tab)+' · '+tab.status+
      (tab.questions?' · '+tab.questions+' open':'')+(tab.protected?' · Check terminal':'')))
    return line
  }))
  $('stopWarning').hidden=!caution
  $('acceptStop').checked=false
  const confirm=$('finish')
  confirm.disabled=caution
  confirm.textContent=group?'Close '+tabs.length+' tab'+(tabs.length===1?'':'s'):'Close tab'
  $('acceptStop').onchange=()=>confirm.disabled=!$('acceptStop').checked
  const runs=Object.fromEntries(tabs.map(t=>[t.id,t.run]))
  confirm.onclick=()=>{
    if(confirm.disabled)return
    dialog.close()
    change({action:'close',group:group?.id,id:tabs[0].id,runs,stop:caution})
  }
  openDialog(dialog)
  $('cancelClose').focus()
}

function closeActive(){
  const modal=document.querySelector('dialog[open]')
  if(modal)return modal.close()
  if(!$('fleet').hidden)return hideFleet()
  if(model?.review)return change({action:'back'})
  const tab=model?.tabs.find(t=>t.id===model.selected)
  if(tab)askClose([tab])
}
function reopenLast(){
  if(!model?.lastClosed||document.querySelector('dialog[open]'))return
  change({action:'review',id:model.lastClosed})
}
function reviewFrame(item){
  const panel=$('review')
  panel.hidden=!item
  $('history').textContent='History · '+model.historyCount
  $('history').title='Search closed sessions · ⌘⇧T to review the latest'
  $('reviewFrame').hidden=!item
  if(!item){
    $('reviewFrame').replaceChildren()
    return
  }
  $('reviewName').textContent=item.name
  $('reviewName').title=item.path
  $('reviewInfo').textContent=[item.workspace,provider(item),item.reason,new Date(item.closed*1000).toLocaleString()].join(' · ')
  $('resume').hidden=!item.resume
  $('resume').textContent=item.resume||''
  $('resume').onclick=()=>change({action:'resume',id:item.id})
  if(!item.resume)$('reviewInfo').textContent+=' · Native resume unavailable'
  $('reviewInfo').title=item.description
  if($('reviewFrame').firstChild?.dataset.key===item.key)return
  const frame=node('iframe','')
  frame.dataset.key=item.key
  frame.kind=item.kind
  frame.title='Read-only review of '+item.name
  frame.className='loading'
  frame.onload=()=>{frame.className='';sendTheme(frame)}
  frame.src='/pane/'+item.key
  $('reviewFrame').replaceChildren(frame)
}
$('back').onclick=()=>change({action:'back'})
$('history').onclick=()=>openPicker('history')
$('cancelClose').onclick=()=>$('closing').close()
$('closeWorkspace').onclick=()=>{
  const group=groupOf(groupId)
  $('editor').close()
  if(group)askClose(groupTabs(group),group)
}
