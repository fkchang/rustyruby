# Session guidance · open design question for the scrum master

Forrest's direction, Dec 21, 2026. Keep this separate from process monitoring.
The desktop should help reduce the amount of unfinished work competing for
attention. Finding session 79 faster is useful. Avoiding an unnecessary
session 80 is more useful.

## Product intent

The cabinet can advance a goal independently. That makes the governing
question “Which outcome advances my values most with the time and resources
we have?” A blocked agent is an observation. Whether to unblock it now, defer
it, finish another task first, or abandon the work requires a decision.

A future scrum-master policy should link sessions to commitments, efforts,
values and goals. Consider expected benefit, remaining effort, confidence,
dependencies and the cost of delay. Keep importance separate from urgency.
Use the calendar, deadlines, lead time and slack to decide when to start.
For instance, a lower-value commitment due January 4 may need attention
before a more important, flexible project. January 4 is an example, not a
commitment. Explain what moved ahead, why, what got displaced, when to
revisit and which evidence is missing. Do not treat “no deadline” as
“no value,” or lack of activity as proof of completion.

Candidate moments: opening a new tab (reuse or resume an effort), returning
cold (one recommended next move), and the end of a work interval (finish,
park, or review for closure). Prefer specific, low-friction suggestions.
No hard session cap, weight formula, urgency threshold or automated
disposition has been chosen. Review with Forrest before making those choices.
The existing GEA census, scrum handback and closure guards remain independent.
A recommendation cannot authorize a tool action.

## Spike 3.5 interface

A local provider can publish an optional UTF-8 JSON snapshot. Set
`RUSTYCANVAS_GUIDANCE` to its absolute path **before launching the viewer**.
The desktop reads this file on Jump queries. Write by atomic rename, with
permissions appropriate for private planning data. Use the full Claude
conversation UUID from the Herdr conversation label, never a tab title or PID.

```json
{
  "version": 1,
  "source": "Example planner",
  "expires_at": "2030-01-02T16:00:00Z",
  "sessions": {
    "11111111-2222-4333-8444-555555555555": {
      "objective": "Deliver the workshop materials",
      "importance": "Medium",
      "urgency": "High",
      "expected_return": "Avoid a missed print window",
      "effort": "20 minutes remaining",
      "deadline": "2030-01-04T09:00:00-08:00",
      "recommendation": "Review the proof today",
      "reason": "Printing needs two days. The roadmap review has a week of slack."
    }
  }
}
```

All session fields are optional display strings. Advice appears separately in
the preview and can be searched with Ctrl-S. The reader ignores unknown
fields, missing or expired snapshots and malformed input. It does not call
a model, execute provider code, change the observed status, reorder the
queue by estimated ROI, or close anything. The snapshot is an integration
point. The scrum master does not produce this new format yet. No provider
is required to use Jump.

Local references: the GEA fleet awareness plan in the Cultiv wiki,
`docs/subsystems/gea-control.md`, `bin/focus-governor`, and the
scrum-master orchestrator and ledger contracts in Cultiv.
