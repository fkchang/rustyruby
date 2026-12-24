# From terminal experiment to production deployment

**December 23, 2026 · RustyRuby / Ratatui**

## Outcome

The Ratatui mass-deploy port was used for a real production deployment of
four services. The operator reported that it worked and that the experience
was roughly the same as the original Ruby/StreamWeaver version. The first
attempt encountered a rejected Kubernetes authentication token; the deploy
stopped. After the operator refreshed the token, a second, explicitly
initiated attempt completed all four services successfully.

This is a useful production validation because it exercised the failure path,
not just the happy path. It shows that replacing the UI did not bypass the
original runner's admin-first failure gate or lose its exit status.

## What was ported

The operator-facing terminal interface and its status model are written in
Ruby compiled to Rust by RustyRuby. Ratatui renders the native application;
the process-stream binding carries the subprocess output into its event loop.
The original Ruby deployment tool still owns Jira discovery, system
classification, scheduling, credentials, Kubernetes calls and deployment
policy. The small CRuby bridge also reuses its existing JSONL recorder.

```mermaid
flowchart LR
    UI[Compiled Ruby / Ratatui UI] --> Bridge[CRuby bridge]
    Bridge --> Runner[Existing Ruby deployment runner]
    Runner --> Kube[Kubernetes]
    Runner -->|Merged output and exit status| Bridge
    Bridge -->|Event stream| UI
    Bridge --> Log[Existing JSONL recorder]
    Log -->|Offline replay| UI
```

The deployment engine was deliberately not rewritten. This is evidence for
incrementally adopting RustyRuby in an existing Ruby workflow, not for an
entirely native or Ruby-free production deployment stack.

## What actually happened

Both recordings are from December 23 in Pacific time (December 24 UTC).
Elapsed times below come from the recorder's monotonic clock, beginning at
runner capture rather than initial UI launch. The duration excludes Jira
discovery, confirmation and the operator's token refresh.

| Attempt | Local start (approx.) | Selected services | Recorded output lines | Recorded elapsed | Exit |
| --- | --- | ---: | ---: | ---: | ---: |
| Authentication failure | 5:23:28 PM | 4 | 15 | 15.335 s | 1 |
| Successful retry | 5:24:56 PM | 4 | 67 | 248.460 s (4m 8.46s) | 0 |

### Attempt 1: authentication failure

| Time from capture | Recorded event |
| ---: | --- |
| 7.010 s | Admin deployment starts |
| 10.408–10.819 s | Kubernetes credential errors and login-required response |
| 10.821 s | `admin FAILED:` marker |
| 12.267 s | Runner explicitly skips the other three services |
| 15.335 s | Process exits with status 1 |

No start markers exist for the other three services. The operator confirmed
that the UI caught the failure and stopped the deploy. The original runner
made the stop decision; the new UI reflected that decision rather than
continuing or automatically retrying. This does not prove that every possible
external operation is reversible or that the failed admin attempt made no
external changes.

### Attempt 2: successful retry

The operator refreshed the Kubernetes token and started a new deployment.
The recording shows admin finishing before the other three workers began.

| Service (aliases) | Start marker | Completion marker | Runner-reported duration |
| --- | ---: | ---: | ---: |
| Admin | 5.912 s | 153.809 s | 147.90 s |
| Worker A | 158.074 s | 239.561 s | 81.49 s |
| Worker B | 158.078 s | 217.279 s | 59.20 s |
| Worker C | 158.080 s | 234.398 s | 76.32 s |

The remaining workers started within six milliseconds of one another in
the captured stream, after admin had completed. Each produced its own
completion marker. The runner exited successfully at 248.460 seconds.
These are observed deployment timings, not a Rust-versus-Ruby benchmark.

## Evidence and offline reproduction

- [Failed attempt (redacted JSONL)](recordings/2026-12-23/auth-failure.jsonl)
- [Successful retry (redacted JSONL)](recordings/2026-12-23/successful-retry.jsonl)

The fixtures preserve every record, timestamp, event order, service start
and completion marker (including duration), and exit status. The three
non-admin service names are replaced with consistent aliases; other raw
output is replaced with placeholders or short authentication/skip summaries.
These are derived from real recordings, not synthetic scenarios, but they
are not verbatim operational logs.

The original, unredacted recordings remain in the deployment tool's
`log/mass-deploy/` directory. Byte-identical private copies and a SHA-256
manifest are also preserved locally under
`target/mass_deploy/production-2026-12-23/`, which is excluded from Git.
Do not publish the originals: they may contain internal operational data.

From the RustyRuby checkout, the packaged launcher can replay either
recording without querying Jira or launching deployment commands:

```sh
target/mass-deploy --replay experiments/mass_deploy/recordings/2026-12-23/auth-failure.jsonl
target/mass-deploy --replay experiments/mass_deploy/recordings/2026-12-23/successful-retry.jsonl
```

Press `y` to start **offline replay**, then `q` to exit. The failed run takes
about 15 seconds and returns a nonzero status; the successful run takes
about four minutes and returns zero. Replay currently marks all incomplete
services as failed at a failed exit; live mode distinguishes `not started`
from `failed`. The recordings themselves preserve the exact start markers
needed to make that distinction.

### Regression verification

`test/production_recordings_test.rb` checks both real traces against the
shared Ruby model, including the admin failure gate, distinct live failure
states, overlapping worker starts, and successful completion. Both tests
passed (27 assertions). The native offline PTY verifier also passed with
temporary 100× accelerated copies of the two fixtures, verifying the
expected final screen and native process exit for each. The saved fixtures
themselves retain the original timestamps.

## What this establishes — and what it does not

- A RustyRuby-compiled native terminal UI can operate an existing production
  Ruby deployment workflow without rewriting the high-risk backend.
- The original admin-first gate, subsequent concurrent workers, and real
  runner result survived the UI replacement.
- The same recording format supports capturing a live session and replaying
  it offline. Real production sessions can now serve as regression fixtures.
- Operator feedback supports rough practical parity with the old UI; it is
  not a formal usability study or evidence of performance improvement.

This is one production session with two attempts, not a guarantee across all
deployment scenarios. The original tool and its credentials remain required
for live operations. No independent post-deployment cluster health check or
benchmark was performed as part of this case study.
