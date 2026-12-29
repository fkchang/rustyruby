# Local browser and element feedback

Try one preview per hosted conversation. The goal is to switch between two
web projects without losing the page, shrinking the chat to a sliver or
sending a comment to the wrong agent.

## Try two applications

From `examples/chat_canvas` in this checkout, with the same Ruby and build
tools as [Red Leader](../CONTRIBUTING.md), run one of these commands.

```sh
./browser-lab --fixture
./browser-lab --claude
```

The first uses offline test receivers. The second runs two normal Claude
Code processes with the user's permissions. There is no automatic prompt.
Both modes run two loopback HTTP servers and a separate viewer, with no
changes to the regular Herdr server. Only the two lab pages auto-open.

* **Orchard** is a produce shop. Add a bag of apples, then use Annotate on
  **Reserve my box**. Ask for a different button color.
* **Orbit** is a release checklist. Tick an item and use Expand. Annotate
  **Ship release** and ask to disable it until all checks pass.
* Use **Show chat** or ⌘K to switch. The remaining cart and checklist state
  should be independent. Use **↻** to see a change made to index.html.
  **Panels** returns to Session Tabs and Working Canvas.

Each live project has its own editable index.html, address.txt and
CLAUDE.md under `.build/preview-lab/claude/{Orchard,Orbit}`. The source templates
are copied on first run. Ports are allocated on each launch. Closing the lab
viewer stops the demo HTTP servers. Live Claude sessions stay in the
`rl-browser-lab` Herdr session until closed. Relaunch the same command to
reconnect. The fixture instead removes its own sessions and files at exit.

## Use with your own project

Start a new agent session from this build. Run your development server as
usual, then use **⌘L**, **Browser**, or a localhost link in terminal output.
The agent can suggest an address with the `preview_browser` MCP tool. Click
the suggested port to open it. Another tab can have a different app even
when both share a working directory. Existing agent processes started
before this change may need a new session to discover the MCP tools.

Use local HTTP with localhost or 127.0.0.1 and an explicit development
port. The desk port, credentials, file URLs and remote navigation are
excluded. The preview is a separate WKWebView with a nonpersistent store,
same-origin navigation policy and content rules restricting subresources.
The inspector runs in its own content world. Pages don't get the desk's
native handlers, terminal keys or folder picker. Use trusted local projects.
This is not a general web browser or a network isolation boundary. External
assets, third-party auth, other ports and iframe targets are out of scope.

## Sending feedback

Annotate changes the next click into a selection. Review the target, write
a comment and optionally include its cropped screenshot. **Add another**
queues more targets, up to eight. **Done** keeps drafts in memory. **Send**
is the only action that delivers the batch. Page text is untrusted.
Review the details before sending. The inspector omits input values,
query strings and fragments. Other visible content can still be sensitive.

StreamWeaver's [annotation snapshot](../webkit/inspect.js) conventions
and Canvas::Session note queue supply element descriptions, order and
batching. See the [license](../vendor/assets/LICENSE-streamweaver-annotations).
The trusted desktop checks the selected tab, view key and run. It checks
the live Herdr process identity and uses the existing answer transport.
Confirmation means the session echoed the prompt. It does not imply the
agent has read the details or changed a file. Check chat before retrying
an unconfirmed delivery. Shell tabs cannot receive feedback.

Only a short comment summary and request ID go through the terminal.
The session's `browser_notes` MCP tool retrieves JSON descriptions and
any selected JPEG crops. The provider can ask permission to read them.
Submitted batches stay in local plaintext under the app's
`preview-notes/<conversation>/<request>.json`, with user-only file
permissions. The app never publishes them to another server itself.
An agent turn can send this content to the configured model provider.

## Implementation and measurements

The [RustyRuby declaration](../app.rb) selects a two-view limit passed
through the GPUI shell to AppKit. Other sessions keep URLs, scroll positions,
layout and unsent notes in the desk's memory. Opening a third app evicts
the least recently used view. Revisiting reloads the URL and attempts to
restore scroll position. Unsaved page state, authentication and history
can be lost on eviction. Closing the viewer clears these memory-only records.

To measure on macOS after building, run the following from examples/chat_canvas
with the runtime Ruby in SW_RUBY, or the default Ruby on PATH.

```sh
python3 browser_lab/measure.py
```

One M3 Pro run used eight isolated Herdr terminals and alternated the two
demo apps. Median physical footprint for the viewer plus WebKit helpers
was 210 MiB before browsing, 219 after one page, 251 after two, 313 after
eight and 322 after returning to the first URL. Helper counts were 3, 4,
5, 5 and 5 respectively. The first URL was fetched again. No page reported
access to the privileged handlers checked by the test. This single short
run includes changes in terminal and canvas resources too. It does not
establish a fixed memory bound or predict heavier development sites.
