# Matched agent sessions

[Protocol](README.md) · [Raw counts](results.jsonl)

| Agent measure | Full | Cached | Change |
|---|---:|---:|---:|
| seconds | 142.39 | 155.33 | +9.1% |
| tokens | 526213 | 597901 | +13.6% |
| fresh | 29907 | 34626 | +15.8% |
| output | 3607 | 4132 | +14.6% |
| uncached | 33514 | 38758 | +15.6% |
| commands | 23 | 25 | +8.7% |

Fresh counts input less cached input. Uncached adds output to fresh input. Times exclude the initial suite run.

| Task | Mode | Seconds | Uncached | Attempts | Reused on last check | Public | Held-out | Full replay | Cached replay |
|---|---|---:|---:|---:|---:|---|---|---|---|
| rates | full | 16.728 | 5443 | 1 | 0 | true | true | true | true |
| rates | cached | 18.022 | 5381 | 1 | 10 | true | true | true | true |
| scores | full | 30.502 | 7076 | 3 | 0 | true | true | true | true |
| scores | cached | 44.957 | 8479 | 5 | 10 | true | true | true | true |
| match | full | 27.366 | 6336 | 2 | 0 | true | true | true | true |
| match | cached | 31.167 | 7136 | 3 | 8 | true | true | true | true |
| crew | full | 18.513 | 3269 | 1 | 0 | true | true | true | true |
| crew | cached | 14.176 | 5303 | 1 | 7 | true | true | true | true |
| team | full | 24.147 | 4616 | 1 | 0 | true | true | true | true |
| team | cached | 19.946 | 5487 | 1 | 10 | true | true | true | true |
| index | full | 25.134 | 6774 | 3 | 0 | true | true | true | true |
| index | cached | 27.062 | 6972 | 3 | 10 | true | true | true | true |

## Same-source replay

Total native regression time across 12 final source trees was 24.558 s full and 11.88 s cached (-51.6%). Cached runs reused 103 of 180 examples. Each run followed a baseline suite on the original code.
