In ~/work/general_tools/rancher-deploy-tool, implement opt-in recording for bin/mass-deploy-sw. Inspect the current CLI and MassDeploySw.start_real_deploy first.

- Support both bare `--record` and `--record PATH`. For bare `--record`, create `log/mass-deploy/mass-deploy-YYYYMMDDTHHMMSS.ffffffZ.jsonl` under the repo using UTC at run start. Create the default directory on demand. Preserve existing recordings on collisions. Show the actual path in the TUI. With no flag, use today's behavior.
- Record the selected systems followed by the existing merged stdout/stderr subprocess stream in arrival order. Write one UTF-8 JSON object per line. Use monotonic integer milliseconds since capture started. Preserve equal-time event order and the original text except for its line terminator. Flush incrementally. Write the final exit status using the same normalization as the existing queue.
- Match this v1 contract consumed by ruby2rust:

      {"type":"header","version":1,"systems":["admin"]}
      {"type":"line","at_ms":0,"text":"deploying admin"}
      {"type":"line","at_ms":5000,"text":"admin deployed in 5.0 seconds"}
      {"type":"exit","at_ms":5100,"status":0}

- Preserve TUI rendering and the real deploy's outcome if opening, writing or closing the recording fails. Surface the recording error once. Keep local logs out of git.
- Add specs using a fake subprocess or event source. Cover default timestamped naming, explicit path, collisions, interleaving, nonzero exit, and a recorder failure. Run the relevant tests locally and document the two command forms. Use fixtures for verification. Do not start a deploy or query Jira.
