# RustyRuby field guides

| Guide | Try it | StreamWeaver source |
| --- | --- | --- |
| [01 · The Ruby Job](the-ruby-job.org) | Compile Rusty’s card. Discover how a blank driver slips past a missing-name check. | [the-ruby-job.rb](the-ruby-job.rb) |
| [02 · Where did the extra hour come from?](one-rule.org) | Keep Grace’s time card at 36 hours. Change a threshold and follow it into three apps. | [one-rule.rb](one-rule.rb) |

## Two ways to read

Open the **.org** file on GitHub or in an Org editor. The headings, code,
tables and instructions work as plain text. GitHub displays a
[static SlimGraphR diagram](one-rule.svg) with the second guide. The tables
show the same events and totals as the illustrated replay.

For a richer view on GitHub, install the optional
[StreamWeaver Doc Viewer for Chrome](https://chromewebstore.google.com/detail/streamweaver-doc-viewer/odjjednfpfiagefgpcfdlelldphmpcgj)
and click **View rendered** in the file toolbar. In the second guide, select
**Replay Friday** and press **Play**. Watch Grace reach 35 hours at noon.
When she reaches 36, only one policy awards overtime. Under **Data and rules**,
zoom in on the interactive Mermaid diagram to trace the two sets of arrows.

[![Friday at the vault, paused after the 36th hour](../../assets/guides/friday-at-the-vault.png)](one-rule.org)

Readers need no local Ruby or StreamWeaver installation to view the guides.

## Update the guides

Edit the matching `.rb` file here. Keep its first-line marker and use
Org-compatible components. Include a text explanation for each diagram.
The exporter in [script/field_guides.rb](../../script/field_guides.rb) uses
SlimGraphR for the static map. If you change the connections, update the
Mermaid source and its SlimGraphR counterpart together. From the repository
root with StreamWeaver 0.3.2, SlimGraphR 0.30.0 and Rake installed, run

```sh
rake docs:export
rake docs:check
git diff -- docs/field-guides
```

Commit the source, Org files and generated SVG together. The Org block uses
`:exports results` with a relative image link. StreamWeaver reads the Mermaid
source and skips that fallback, so readers see the map once in either view.

These tasks evaluate the guide sources, so run them only on code you trust.
They are optional
for building RustyRuby. To preview one export locally, run
`streamweaver canvas-read docs/field-guides/one-rule.org`.
