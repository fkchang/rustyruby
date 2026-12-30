# Red Leader · Agent workspaces

Follow the [source guide](../CONTRIBUTING.md), then run `bin/redleader` from the checkout. One viewer holds the saved layout. The desktop uses GPUI and WKWebView, with a local xterm.js view
in the center and a separate six-tab panel and StreamWeaver canvas for each conversation.

## Local web preview

**⌘L** opens the local browser for this conversation. **Expand** gives the
page the whole work area. **Panels** restores the StreamWeaver view.
Use **Annotate** to pick an element and review a comment or screenshot
before sending it to the session. See the [two-app demo](../browser_lab/README.md)
for the agent tools, privacy boundaries and cache behavior.

## Using the desktop

* **Needs you** lists live requests for input and errors. **Decisions**
  separately lists sessions with open questions. An agent can be working
  or ready while an earlier question remains open.
* The title bar sidebar icons hide the workspaces and StreamWeaver panels.
  Click either panel heading to collapse it. Expand fills the working area
  and Escape restores the split. Divider positions and sidebar preferences
  persist. New decisions and artifacts can reopen individual sections
  according to Settings. An explicitly hidden sidebar stays hidden until
  you open it or choose a decision.
* In **New workspace** (⌘N), enter a name and click **Choose folder…** or
  type a project path. Cancel keeps the previous path. **Start** opens a
  Claude Code, Codex, Pi or shell tab. Several workspaces can use one directory.
* **New tab** or the plus on a workspace opens the same choice of tab types.
  Click a workspace heading to return to its last tab. Use the menu at the
  top left to hide the rail. **Edit tab** renames or moves an existing
  session without changing its process or working directory.
* **Settings** has separate themes for the app and the terminal. Match system
  follows macOS between Light and Dark. Colors that an agent writes into a
  canvas, or a program writes to the terminal, stay as written. If a canvas sets
  only a background, its text turns dark or white to stay readable. The
  Default terminal theme changes with the app theme. Pick any other to keep it.
  Light (default) with Default is the original look.
* **Settings** also changes the font, size and ligatures in every terminal tab,
  and whether terminals draw with the GPU. Turning that off saves memory, but
  scrolling and full-screen programs draw more slowly.
  The font list shows installed fonts that macOS marks as monospaced, plus SF Mono.
  Restart Red Leader after installing a font.
* **⌘N** starts a workspace, **⌘T** starts a tab in the current workspace,
  **⌘E** edits the current tab and **⌘,** opens Settings. **⌘Q** quits the viewer. Sessions keep running.
* **⌃Tab** and **⌃⇧Tab** move to the next and previous tab in the current workspace.
  They work from the terminal and panel fields. An open dialog keeps focus.
* **Jump** (⌘K) searches across hosted sessions, including unloaded ones.
  Each word can match anywhere, with exact hits ahead of subsequences.
  Use ↑/↓ or Ctrl-P/N to preview, Return to switch and Esc to cancel.
  Ctrl-E limits search to effort and workspace, Ctrl-S includes the brief,
  next step and guidance, Ctrl-D restores session names, workspace, effort,
  status, location and recent artifact titles. The new tab dialog offers
  related sessions to continue before starting another process.
* Three recent panes stay mounted. Each older pane loses its terminal
  attachment, WebKit document and full projection. Herdr keeps the process.
  The in-memory checkpoint keeps the selected session tab, decision drafts,
  selected revision and basic form edits. Cold returns reconstruct the
  view. They do not replay a button click, so recalculate derived values.
  Terminal scroll position and transient widget state can reset on eviction.
* The desktop restores workspace names, group membership and last selected
  tab from `~/Library/Application Support/RustyCanvas/workspaces.json`.
  Existing installations keep their RustyRuby Claude directory and terminal labels.
  Unsaved field edits and scroll positions are in-memory only. Closed sessions live in History alongside this layout.
* This viewer discovers labelled RustyRuby Claude terminals in the
  `rustyruby-claude` Herdr session. Other iTerm or standalone CLI sessions
  can appear in GEA but are not adopted. A legacy demo tab is marked
  Restricted. New tabs use the normal profile.

## Keyboard navigation

Click **Focus ⌘⇧F** in the bottom bar or press **⌘⇧F** and release.
Tab, Shift-Tab and the arrows move the outline without typing in a panel.
Return focuses the highlighted panel. Escape returns to the original control.
Click a panel name in the chooser to go there directly.

| First key after ⌘⇧F | Destination |
| --- | --- |
| ← or → | Workspace list or last visible right panel |
| ↑ or ↓ | Session Tabs or Working Canvas |
| J or B | Terminal or browser |
| Tab or Shift-Tab | Next or previous visible panel |

In the workspace list, use ↑ and ↓ or Ctrl-P and Ctrl-N to browse.
Left folds a group, Right expands it and Return switches sessions.
Use ← and → on a Session Tabs or canvas tab strip. **⌘⇧]** and **⌘⇧[**
switch tabs in the visible canvas even from a form field.
Tab and Shift-Tab move between controls in the current panel. The terminal
and browser keep their own Tab behavior. Press **⌘/** for Keyboard Help.

**⌘⇧L** opens the layout palette in an agent session. Ctrl-X also opens it
from app controls. The terminal, page and text fields keep Ctrl-X.
Search by name or alias, move with ↑ and ↓ or Ctrl-P and Ctrl-N, then
press Return. You can also use these shortcuts while the palette is open.

| Key | Layout |
| --- | --- |
| Ctrl-A | Show all panels |
| Ctrl-B | Maximize browser |
| Ctrl-L | Show both right panels only |
| Ctrl-C | Show chat only |
| Ctrl-S or Ctrl-W | Maximize Session Tabs or Working Canvas |
| Ctrl-G or Ctrl-T | Toggle workspace sidebar or both right panels |
| Ctrl-R | Restore the layout and focus from before the first change |

Temporary layouts belong to the session. Switching sessions leaves the
other session’s panels alone. Shell tabs have no agent panels.

## Fleet

Choose **Fleet** above Workspaces. The **Sector map** groups sessions
by project directory. Click a planet to see its sessions. **Flight board**
lists individual sessions. Search by project, name, provider or state.
**Needs you** includes unanswered decisions, errors and requests for input
across both hosts. The sidebar counts only hosted requests and lists
decisions separately. Select a session to inspect it, then **Open session**
to switch. **Back to session** dismisses Fleet without switching.

Without plugins, Fleet shows only hosted sessions. If the optional Cultiv
provider is enabled, Fleet also reads its local pulse and census on launch,
on opening Fleet and every 30 seconds while visible. It skips pulses older
than ten minutes, ambiguous pane matches and process mismatches.
When only the pane map is older than two hours, Fleet still shows matching
live sessions. The footer dates the last known map and **Reveal in iTerm**
stays disabled until a fresh map arrives.

The optional integration reads names, directories
and status for display. It does not send inventory to the agent or canvas.

**Reveal in iTerm** checks the selected conversation against the latest
files and asks the provider's Jump adapter to locate the pane in live
iTerm topology. This requires the provider's iTerm integration. The action
only changes focus. It cannot adopt, type in or close an external session.

## Close, find and resume

* **×** on a tab or **⌘W** asks before ending the process. The workspace
  menu offers **Close workspace** with a list of affected tabs. Check for
  running work and unsaved changes. Herdr can force a process to stop.
  Working, waiting, uncertain or unanswered sessions require an extra
  acknowledgement. Red Leader never deletes the working directory, Git
  worktree, journal or CLI transcript.
* Exiting the CLI directly also moves the session to **History**. The
  viewer reconciles Herdr's live terminals on activity, periodically and at
  startup. An exit while detached appears on the next launch. The last
  exit removes the empty group. Launch without a project to keep it closed.
* Search **History** or type in **⌘K**. **⌘⇧T** reviews the latest closure.
  Review shows recorded prompts, replies, decisions and saved canvas views.
  It starts no agent and offers no terminal input. Coverage depends on what
  the CLI recorded. Terminal scrollback and unsaved edits are unavailable.
* **Resume** reopens one conversation in its previous workspace. Claude
  needs a local transcript, Codex needs a thread ID from a completion
  notification and Pi needs its saved session file. The CLI controls
  whether it can restore that conversation. A shell opens a fresh process
  in the same folder. Missing projects and restricted sessions stay
  review-only. A resumed conversation leaves History until it exits again.
* The viewer derives local search terms and a description from the
  session name, brief, canvas titles and recorded messages when available.
  This can include private text in the layout file. There is no additional
  model request, task completion or notification to an external service.

## Launch details

* For another project use `examples/chat_canvas/run --claude /path/to/project`.
  An explicit path selects an existing normal tab in that folder or
  starts one. Without a path the previous selection is restored. A fresh
  installation uses the configured default directory or the launch directory.
* This launches the installed Claude binary with normal setting sources,
  skills, tools, plugins, hooks and MCP discovery. Review any trust and
  permission prompts in Claude. The app adds process-local hooks, the
  rustycanvas MCP server and an appended panel instruction. The only added allow rules
  cover rustycanvas publish and inspect_canvas. No settings
  files are edited. Herdr supplies the terminal environment. Shell aliases
  and integrations requiring iTerm itself may behave differently.
* Try “Show me StreamWeaver architecture
  and timing in two tabs with Mermaid diagrams. Ask me which to expand.”
  Answer the question from Decide. Permission dialogs belong in Claude.
* Closing the window (⌘⇧W) or quitting the viewer detaches it. Relaunch to
  reattach to surviving terminals. A reboot can end processes. History can
  help recover a saved conversation after that.

## Codex

Choose **New tab → Codex** or run `bin/redleader --codex .` from the
repository. Red Leader starts the real interactive Codex CLI in Herdr.
It checks ChatGPT login status and removes API key environment variables
from the child. Project permissions remain in Codex. Only the two local
panel tools have process-specific approval overrides.

For that process the launcher supplies developer instructions, a private
MCP server and a turn-completion notification command. This replaces any
configured developer instructions and notify command for the tab. No
Codex settings file is edited. The CLI passes the turn text to the notification
program as a local command argument. Use synthetic data in this preview.
Working Canvas can update during the turn. Decide and answer confirmations
follow the CLI completion notification. An interrupted turn can leave an
unconfirmed answer. Check the terminal before resending. The desktop
ChatGPT app is independent of these sessions. Process-local overrides can
put Codex in embedded mode. Desktop-specific IPC plugins such as
claude-uds-bridge may report a SessionStart warning there. F2 shows
startup warnings and /hooks lists installed hooks. Red Leader uses the
local MCP tools and completion notification independently of that bridge.

## Canvas awareness

The hosted Claude prompt hook reads [canvas-guide.md](canvas-guide.md)
on every submission. No user-level skill installation is required. It
distinguishes the six persistent tabs from the generated working canvas.
A null canvas preserves the previous view. The post-tool hook looks for
the matching projection for up to two seconds and reports pending, rendered
or failed. Rendering here means the Ruby worker returned accepted output.
Only a browser or a human can confirm the resulting visual.

New Claude processes expose a read-only `mcp__rustycanvas__inspect_canvas`
tool for the latest submitted fragment and its status, including failed
attempts. It reads the last MiB of each of this session's two logs and can
miss older revisions. It cannot see which version the user selected, local
form edits, answers or other tabs. A running process picks up hook changes
on the next prompt, but reattaching an old process does not reload its
stdio tool list. Use a fresh Claude tab to get the new tool.

## Decision delivery

**Send answer** journals the selected option and note, then asks Herdr to
submit one message to the originating terminal. A successful terminal RPC
alone cannot move a question to Decided. The session's UserPromptSubmit
hook must echo the message. This confirms prompt submission, not model
completion, tool execution, or a business approval. The terminal and
Decided tab both show what was submitted.

If no matching prompt arrives within 20 seconds, the panel keeps the
decision open, preserves the selection, and flags delivery as unconfirmed.
Check the terminal before retrying. The desktop never retries automatically.
A late matching prompt can still confirm the answer. Legacy sent events
keep their original meaning.

**Ordinary replies.** The prompt hook supplies up to twelve open questions
with stable IDs from the session journal. Claude can publish decisions with
a matching quote from the current user prompt or a reason for superseding a
question. This is the agent's interpretation. The host checks that the
quote occurs in the prompt, but cannot verify its meaning. It never uses
these annotations to submit an answer or grant a permission. If another
turn finishes first, the card is marked for review. No model is called to
classify historical messages. Existing Claude processes may still have
the old MCP schema until a new session starts.

**Local correction.** Already answered and No longer relevant append a
journal event without touching the terminal. Remind next turn keeps the
card available to restore and removes it from the sidebar count until the
next completed turn. Mounted tabs and the lightweight index use the same
decision logic on replay.

The workspace recovers from a missing Stop hook when Herdr reports
idle or done after the last working event. Permission prompts stay in
Claude and are never answered by the canvas.

## GEA session review

When enabled in the [user configuration](../config.example.yml), the GEA button shows a Claude fleet review alongside the six session tabs.
It uses the local Cultiv `bin/scrum-master sessions --json` command (which
refreshes fleet-pulse), the latest GEA census and Herdr terminal reports.
It checks on launch, on opening the panel, on Refresh and every five
minutes while the application is visible and the dialog is closed.
The normal Claude workspace works without Cultiv. Unavailable data is
labelled. Review suggestions pause if the census is older than two hours.

Only exact worker-session matches with the same session ID, PID and
acknowledged handback in the census qualify for closure review. The
scrum master must mark the session closable, the fleet must report idle,
and the census must indicate finished-but-live with no newer work. A
current, busy or permission-blocked session is excluded. This is a hint
for human triage. It never signals, closes, parks or adopts a session.

For this session the panel can insert the existing `/register` or
`/handback` command in the Claude prompt. Supply the task or details and
press Return yourself. These commands retain their existing store-write
semantics. The panel does not infer a commitment, send a message or
automatically register the session. Fleet data is rendered only in the
trusted desktop, separate from the model and generated canvas.

## Implementation

Herdr Core owns the process in the dedicated rustyruby-claude session.
The client uses hc connect, a framed attach for terminal bytes, keyboard
and resize, and an independent events subscription for reported activity.
The terminal endpoint is private to the local workspace, fixed to that
terminal and separate from the generated canvas. There is no general
command API in the webview. The app never sends a trust approval.

Process-scoped Claude hooks record submitted prompts, completion and
permission events. The workspace MCP server accepts display data and
StreamWeaver Ruby for the existing isolated worker. The host derives
session tabs from the journal even across a disconnect. If Claude skips
publish, a Stop hook provides a basic brief and trail from the last reply.
Rich findings, questions and new diagrams require Claude to call publish.
The six tabs update separately from the terminal, which remains interactive.

The native window reads the monospaced families at launch and injects their
names into the settings page. Font names go into terminal CSS, so the server
rejects quotes and other CSS punctuation. WebKit draws user-installed fonts in
page text but ignores them in canvas text measurement. The terminal page hides
OffscreenCanvas so xterm measures page text instead. A hidden terminal cannot
be measured, so new font settings wait until it is visible.

Each read of the terminal stream returns everything that has arrived. If a
program marked an update as unfinished (mode 2026), the read waits up to 20 ms
for each next piece. One request per piece made held keys jerky in btop.

xterm draws with WebGL. That splits ligatures and joined emoji by cell, so
`terminal.js` marks those runs and WebGL draws each as one shape. Only symbols
and `www` are marked, so a font that joins other letters shows them apart.
WebKit's canvas uses installed fonts only while it is in the page, so the glyph
canvas is attached before xterm draws ahead of time. A loaded terminal keeps
its WebGL context while hidden and gives it up when the desk unloads it. If
WebGL fails, xterm draws page text until the pane reloads or the GPU setting is
turned off and on.

`themes.rb` holds every app theme. Pages use its color names, never literal
colors. To add a theme, define the same names and list it in `APP` with its
matching terminal theme. A test requires text contrast of at least 4.5:1.
The server writes the saved theme into each page, and later changes arrive as
messages. The working canvas is sandboxed, so it receives only the theme name.
Terminal palettes are in `vendor/assets/terminal-themes.json`, with credits
beside it. On light terminal themes xterm adjusts program colors that would be
hard to read. The page can ask the native window for a light, dark or system
title bar only. Fleet keeps its own night colors in every theme.

Session files are local plaintext beside workspaces.json.
Herdr and Claude maintain their own normal session state too. A live session
retains its original launch configuration. Review it before use with private data.

## Jump integration

When explicitly enabled, `lib/cultiv_fleet/jump.rb` from the configured Cultiv root
supplies the same pure row ordering, effort lookup and preview behind
`bin/jump`. The adapter reads the saved census by UUID and maps a copy to
hosted panes. It doesn't open iTerm, update the census or require fzf.
Live permission prompts take precedence. A local fallback
works without Cultiv. The search matcher is authored in Ruby and compiled
by RustyRuby as a separate release binary. It supports word and subsequence
matches, not the full fzf query language.

One Herdr event subscription covers the desktop. Cold summaries read new
journal lines on the next poll. The viewer keeps a small checkpoint per
visited session. The three-pane limit does not cap live Claude processes,
terminal history or the size of a single active conversation.

See [guidance provider contract](guidance.md) for local integration and the
[scaling measurements](../scale/README.md) for benchmark scope and limits.

## Verification

From examples/chat_canvas run `ruby -EUTF-8 hosted_test.rb`.
The test uses a private temporary Herdr session, a real PTY, synthetic hook
and MCP input, and the real renderer. It checks keyboard input, disconnect,
reconnect to the same PID, processing while detached, an in-card answer
and blocking while a program reports a permission prompt. No model is called.

Run `ruby -EUTF-8 desk_test.rb` from examples/chat_canvas
for isolated multi-session checks. Two disposable PTYs exercise session-specific
state and artifact URLs, an inactive session receiving a decision, layout
editing, guarded closure, read-only review and viewer restart without a model call.

Run `ruby -EUTF-8 jump_test.rb` after building with the launcher to check search and the optional guidance input.

## Trail

Trail reconstructs the timeline from the journal, newest first. Accepted
decision closures link to the matching Decided card, even in Earlier entries.
Already answered records a local correction at click time. It sends no message.
Dismissals and superseded decisions retain their own labels. Progress links
to the chat turn. Successful canvas revisions link to the saved view, with
consecutive identical title and source omitted from Trail. Tab switches,
snoozes and layout changes stay out of the timeline.
