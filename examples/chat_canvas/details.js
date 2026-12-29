'use strict'
function answer(questions) {
  submit({answers:questions.map(q=>({id:q.id,...drafts.get(q.id)}))})
}
function decision(q) {
  const card = element('div',null,'decision')
  const saved = state.delivery?.answers?.find(a=>a.id===q.id)
  const draft = drafts.get(q.id) || {choice:saved?.choice??q.options[0],note:saved?.note??''}
  drafts.set(q.id,draft)
  const heading = element('div',null,'row')
  heading.append(element('small',q.snoozed?'Until next turn':q.review?'Review · chat continued':q.blocking?'Decision requested':'Whenever','tag'),link(q.turn))
  card.append(heading,element('h3',q.question),element('strong',q.options[0]),element('p',q.why))
  if(reviewing)return card
  for(const option of q.snoozed?[]:q.options) {
    const label = element('label'), input = element('input')
    input.type = 'radio'; input.name = 'choice'+q.id; input.checked = draft.choice === option
    input.onchange = () => draft.choice = option
    label.append(input, ' '+option);card.append(label)
  }
  const row = element('div',null,'row'), note = element('textarea')
  note.rows=1;note.placeholder='Optional note'; note.value=draft.note; note.maxLength=1000
  note.oninput = () => draft.note = note.value
  row.append(note,button('Send answer',()=>answer([q]),'primary','Send this answer to the agent.'))
  if(!q.snoozed)card.append(row)
  if(hosted){
    const local=element('div',null,'local')
    const mark=(label,action)=>{
      const b=button(label,()=>submit({decision:q.id,action}))
      b.title='Update the panel only. Sends nothing to the agent.'
      local.append(b)
    }
    mark('Already answered','answered')
    mark('No longer relevant','dismissed')
    mark(q.snoozed?'Restore':'Remind next turn',q.snoozed?'restore':'snooze')
    card.append(local)
  }
  return card
}
function trailEntry(item){
  const row=element('div',null,'trail-entry')
  const labels={answered:'Decision resolved',dismissed:'Decision dismissed',superseded:'Decision superseded'}
  const kind=item.kind==='canvas'?'Canvas v'+item.revision:item.kind==='decision'?labels[item.outcome]:'Progress'
  const date=new Date(item.time)
  const when=date.toLocaleString(undefined,{month:'short',day:'numeric',hour:'numeric',minute:'2-digit',second:'2-digit'})
  row.append(element('small',when+' · '+item.actor+' · '+kind),element('div',item.text))
  if(item.kind==='decision'){
    const decision=state.decided.find(d=>d.id===item.decision)
    if(decision)row.append(element('small',decision.answer),button('View decision',()=>{
      current=3
      details()
      const target=$('decision-'+item.decision)
      const older=target.closest('details')
      if(older)older.open=true
      target.scrollIntoView({block:'nearest'})
      target.animate([{background:getComputedStyle(document.documentElement).getPropertyValue('--flash')},{background:'transparent'}],1700)
    },'source','Find this answer in Decided.'))
  }else if(item.kind==='canvas'){
    row.append(button('View revision',()=>{
      panels.show('canvas')
      display(state.artifacts.find(a=>a.id===item.artifact))
    },'source','Show this version in the working canvas.'))
  }else row.append(link(item.turn))
  return row
}
const tabHints=['Review and answer pending questions.','See the goal, current work and next steps.',
  'Read discoveries from this session.','Review previous decisions and answers.',
  'Browse canvas versions and open documents.','Follow progress, decisions and canvas updates in order.']
function details() {
  const {questions,brief,findings,decided,artifacts,trail} = state
  const count = questions.filter(q=>q.blocking&&!q.review&&!q.snoozed).length
  $('tabs').replaceChildren(...labels.map((label,n)=>button(label+(!n&&questions.length?
    ' ('+(count&&!hosted?count+' blocking':questions.length)+')':''),()=>{current=n;details();$('detail').scrollTop=0},current===n?'active':'',tabHints[n])))
  const body = $('detail')
  body.replaceChildren()
  if(current===0 && questions.length) {
    questions.forEach(q=>body.append(decision(q)))
    const active=questions.filter(q=>!q.snoozed)
    if(!reviewing&&active.length>1)body.append(button('Send all answers',()=>answer(active),'primary','Send answers for all active questions together.'))
  } else if(current<2) {
    if(!current)body.append(element('h3','Nothing needs you'))
    if(!brief)body.append(element('p',reviewing?'No brief was recorded.':hosted?'Check '+terminalName+' on the left. After your first turn, the brief and decisions appear here.':'Your first message starts the session.'))
    else for(const key of ['changed','goal','now','next']) {
      const row = element('p',null,'brief-line')
      row.append(element('strong',key[0].toUpperCase()+key.slice(1)+'  '),brief[key])
      body.append(row)
    }
  } else if(current===4) {
    const actions=element('div',null,'row')
    actions.append(button('Design note',openDesign,'','Open the design note in the canvas.'),button('Open .rb, .md or .org…',()=>$('file').click(),'','View a local Ruby, Markdown or Org file.'))
    if(!reviewing)body.append(actions)
    for(const [index,a] of [...artifacts].reverse().entries()) {
      const row=element('p')
      row.append(button('v'+(artifacts.length-index)+' · '+a.title,()=>{panels.show('canvas');display(a)},'','Show this version in the working canvas.'),button('Ruby',()=>source(a),'source','View this version’s Ruby source.'))
      body.append(row)
    }
  } else {
    const list = current===2?findings:current===3?decided:trail
    const older = element('details')
    older.append(element('summary','Earlier entries ('+(list.length-5)+')'))
    list.forEach((item,n)=>{
      const row=element('p')
      if(current===5){
        ;(n<5?body:older).append(trailEntry(item))
        return
      }
      if(current===3)row.id='decision-'+item.id
      if(item.question)row.append(element('strong',item.question+'\n'))
      if(item.time)row.append(element('small',new Date(item.time).toLocaleTimeString()+'  '))
      row.append(item.source==='agent'?(hosted?terminalName+' · ':state.fixture?'Fixture · ':'Codex · '):item.source==='panel'?'You · ':item.source==='user'?'You · ':'',item.answer||item.text,' ',link(item.turn))
      ;(n<5?body:older).append(row)
    })
    if(list.length>5)body.append(older)
  }
  if(!body.children.length)body.append(element('p','No '+labels[current].toLowerCase()+' yet.','muted'))
  controls()
}
