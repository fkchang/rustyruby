# streamweaver-doc: v1
use_theme :doc
use_stylesheet <<~CSS
  body.sw-theme-doc > #app-container {max-width: 1240px; margin: 0 auto; color: #263e42}
  .sw-theme-doc .sgr-diagram {min-width: 940px !important; max-width: 1130px !important}
  .sw-theme-doc .markdown-content {max-width: 84ch}
  .sw-theme-doc .sw-doc-header__title {color: #153c40}
  .sw-theme-doc .sw-comparison__panel {border-top-color:#28796b !important}
  @media(max-width:760px) {
    body.sw-theme-doc > #app-container {padding: 16px; max-width: 100vw; box-sizing: border-box}
    .sw-theme-doc .sw-table {display:block; overflow:auto}
    .sw-theme-doc .sw-table td:not(:first-child) {min-width: 185px}
    .sw-theme-doc .sw-doc-header__title {font-size: 30px}
  }
  @media print {
    .sw-theme-doc .sgr-diagram {min-width:0 !important}
    [role=region],tr {break-inside:avoid}
    .sw-sidebar-toc {display:none}
  }
CSS
sidebar_toc sections: [
  {id: 'evidence', label: 'What we learned'},
  {id: 'boundary', label: 'Where guidance lives'},
  {id: 'example', label: 'One real decision'},
  {id: 'proof', label: 'What to prove next'}
]
doc_header eyebrow: 'WORKING NOTE  /  DECEMBER 2026',
           title: 'When should an agent ask for context?',
           pills: ['Agent workspace', {text: 'Proposed direction', variant: :warn}]

md <<~MD
  **Keep chat at the center and the work in view.** Give the agent enough information to use its tools. Let it ask for outside help when a missing fact could change a decision.

  The desktop already has a use. The next move is to collect the rough edges from real work and fix them before starting another spike.
MD

doc_section_header '01', 'What the sandbox request taught us', id: 'evidence'
md <<~MD
  A developer needed a Salesforce sandbox. The session already had a project directory, its knowledge base and Claude Code's usual tools. Forrest considers the work nearly complete. The one extra thing the agent needed to learn was how to use the panel beside the conversation.

  A question appeared in **Decide**. The user clicked **Send answer**, but the choice never appeared in the conversation. The original log could not establish why. We later observed a stale Working indicator while Claude was idle. More task background would not have fixed either problem.
MD
diagram :sequence, title: 'How an answer is confirmed today' do
  participant :person, 'You'
  participant :panel, 'Decide', emphasis: true
  participant :terminal, 'Herdr'
  participant :agent, 'Claude Code'
  message :person, :panel, 'Choose and send'
  message :panel, :terminal, 'Submit answer'
  message :terminal, :agent, 'Enter prompt'
  message :agent, :panel, 'Matching prompt hook', dashed: true
  message :panel, :person, 'Move to Decided', dashed: true
end
callout variant: :info, title: 'What counts as evidence' do
  md 'The corrected delivery path passed a separate live test. A matching prompt confirms submission. It says nothing about whether a sandbox exists or whether anyone approved a production change.'
end

md <<~MD
  **Keep this case as a baseline.** If a future context feature adds a calendar summary, a fleet report or an extra model call here, it must show which decision changed. Otherwise leave it out.
MD

doc_section_header '02', 'Where guidance belongs', id: 'boundary'
md <<~MD
  There are two different questions. **How do I use this workspace?** belongs to the host. **What should I do next, given my responsibilities?** belongs to the caller and whichever guidance source it chooses.

  Today the host supplies canvas instructions, tracks the conversation and can display guidance from an optional local file in Jump. The lookup below is a proposal. It should work with the desktop closed.
MD
diagram :architecture, title: 'Proposed callers and sources' do
  external :cli, 'CLI agent'
  external :desk, 'Desktop'
  external :other, 'Dashboard or secretary'
  node :lookup, 'Guidance lookup', emphasis: true
  node :cultiv, 'Cultiv adapter'
  node :custom, 'Other adapter'
  flow :cli, :lookup
  flow :desk, :lookup
  flow :other, :lookup
  flow :lookup, :cultiv
  flow :lookup, :custom
end
md <<~MD
  The arrows show who can ask whom. Each caller chooses one source. A shell command with JSON input and output is enough to try it. The adapter can call the CLIs already in use. A different organization can choose a different source or run without one.
MD
table headers: ['Layer', 'Responsibility', 'Example'], rows: [
  ['Host', 'Supply relevant operating instructions.', 'Publish a working view. Put questions in Decide.'],
  ['Caller', 'Name the decision, objective and known constraints.', 'Can I park this session without blocking anyone?'],
  ['Source', 'Return evidence, uncertainty and an optional recommendation.', 'The handback was acknowledged. New work followed it.'],
  ['Person', 'Review the consequence and choose.', 'Keep it open until the newer work is reviewed.']
]
md <<~MD
  A caller may provide a role, project, time horizon, outcome reference and specific question. It should be able to say what it already knows. A claimed role cannot grant access. The source applies its own permissions, returns the smallest useful answer and can say *no relevant evidence*.

  Keep existing ownership. UTF holds task state, UKF supplies knowledge, and the scrum master records commitments and handbacks. Dot, Muse and Duet could request different views through their existing bridges. A recommendation carries no permission to act or message anyone.
MD

doc_section_header '03', 'One decision worth testing', id: 'example'
md <<~MD
  **Which session can I safely put away?** During a previous fleet review, the scrum master identified 12 candidates. Seven had evidence of later activity. Five remained worth checking. These counts describe that review, not today's workload.

  This is the first place to test guidance because the additional evidence changed the shortlist. The current GEA panel already performs the cross-check. Start with that result and see whether another caller needs it.
MD
diagram :bar, title: 'One fleet review', unit: 'sessions' do
  scale min: 0, max: 12
  category :later, 'Later activity', 7
  category :review, 'Review for closure', 5
end
comparison before_label: 'During a coding session', after_label: 'During a fleet review' do
  before do
    md 'The agent is preparing a sandbox runbook. Keep the fleet review out of its prompt. The developer can still open GEA.'
  end
  after do
    md 'The scrum master is reducing open work. Retrieve the receipt, newer activity and outstanding questions. Show the evidence before suggesting closure.'
  end
end
md <<~MD
  **A sample exchange, in plain language**

  *Caller* — “I’m reviewing session A for closure. I have an acknowledged handback. Was there later work?”

  *Reply* — “Keep it open for review. The last recorded work came after that handback. Here are the two records and when I checked them.”

  The same session can be idle and worth keeping. If the activity source is stale or unavailable, the reply should say “unknown” and name what would settle it.

  **Importance and urgency can disagree.** Suppose a lower-value deliverable is due January 4 and needs two days of outside review. The useful question is when to hand it off and what would slip. Show the latest safe start, expected benefit, remaining effort and the consequence of waiting. Missing lead time is a reason to ask. January 4 is illustrative.

  An inspector could start as a single expandable explanation under a recommendation. It should answer “Why this, why now, according to whom, and how current is it?” Keep the observed state, the advice and the user's decision separate.
MD

doc_section_header '04', 'What earns the next spike?', id: 'proof'
md <<~MD
  Use Spike-Driven Requirements Discovery. Pick a real interruption, make the smallest change that addresses it, use it during actual work, then write down what changed. These are possible experiments, not a committed backlog.
MD
table headers: ['When', 'Try', 'What would justify more work?'], rows: [
  ['Now', 'Keep the current layout. Collect the next usability fixes.', 'A real task exposes a recurring interruption.'],
  ['Next review', 'Have one caller ask about one session using the current GEA evidence.', 'A better decision or less hunting than opening the panel.'],
  ['Second caller', 'Answer the same question from a CLI with the desktop closed.', 'Both callers need the same evidence and freshness rules.'],
  ['Portability', 'Try Claude Code, Codex, Copilot and Gemini with Cultiv off and on.', 'Each can retrieve an allowed fact. Missing access stays explicit.'],
  ['Only if needed', 'Add a narrow automatic trigger, cache or dedicated inspector.', 'Repeated misses, duplicate reads or unexplained recommendations justify it.']
]
callout variant: :decision, title: 'Stop if the existing workflow wins' do
  md 'If the regular CLI or panel already answers the question, keep using it. Record the outcome, avoid an extra dependency and move on.'
end
md <<~MD
  **A concrete issue to revisit.** SlimGraphR drew the three figures in this StreamWeaver export. The same Ruby fragments exposed a gap in the desktop. Its filter removed diagram styles and arrow markers. The bar chart could not load Ruby’s Unicode normalization library inside the isolated worker. Try these same figures side by side after a fix. Check labels, arrows, legibility at panel width and the continued isolation of generated content.

  **What can wait.** A shared engine, plugin registry, permanent service and automatic prioritization each need a use case. Reuse Kiln where its lifecycle fits. Compile a Ruby path with RustyRuby when measurement gives us a reason.

  **Naming remains open too.** RustyRuby is the compiler and StreamWeaver is the UI toolkit. The desktop still carries two working labels. Choose a product name when we can describe what someone comes back to do.
MD
