# RustyRuby field guides

| Guide | Try it | StreamWeaver source |
| --- | --- | --- |
| [01 · The Ruby Job](the-ruby-job.org) | Compile Rusty’s card. Discover how a blank driver slips past a missing-name check. | [the-ruby-job.rb](the-ruby-job.rb) |
| [02 · Where did the extra hour come from?](one-rule.org) | Keep Grace’s time card at 36 hours. Change a threshold and follow it into three apps. | [one-rule.rb](one-rule.rb) |

## Two ways to read

Open the **.org** file on GitHub or in an Org editor. The headings, code,
tables and instructions work as plain text. Each diagram has a prose explanation.

For a richer view on GitHub, install the optional
[StreamWeaver Doc Viewer for Chrome](https://chromewebstore.google.com/detail/streamweaver-doc-viewer/odjjednfpfiagefgpcfdlelldphmpcgj)
and click **View rendered** in the file toolbar. Try the second guide to
see the navigation sidebar, side-by-side policies, highlighted Ruby and
diagram. You can also open the corresponding Ruby source in the viewer.
Readers need no local Ruby or StreamWeaver installation to view the guides.

## Edit one source

Edit the matching `.rb` file here. Keep its first-line marker and use
Org-compatible components. Include a text explanation for each diagram.
From the repository root with StreamWeaver 0.3.2 and Rake installed, run

```sh
rake docs:export
rake docs:check
git diff -- docs/field-guides
```

Commit the source and generated Org files together. These tasks evaluate
the guide sources, so run them only on code you trust. They are optional
for building RustyRuby. To preview one export locally, run
`streamweaver canvas-read docs/field-guides/one-rule.org`.
