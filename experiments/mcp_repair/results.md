# CLI and MCP results

[Protocol](README.md) · [Numeric receipts](results.jsonl)

Calls count completed model responses. Fresh input excludes cached input. Uncached adds output to fresh input. Applied counts sessions with recorded repair writes.

## Six ordinary tasks

| Workflow | calls | seconds | uncached | fresh | output | total | shell | mcp | applied | passed |
|---|---|---|---|---|---|---|---|---|---|---|
| plain | 34 | 123.464 | 31123 | 28009 | 3114 | 524015 | 22 | 0 | 0 | 6 |
| cli | 35 | 131.339 | 32227 | 28981 | 3246 | 536607 | 25 | 0 | 2 | 6 |
| mcp | 44 | 137.88 | 37394 | 33949 | 3445 | 681165 | 20 | 8 | 0 | 6 |
| integrated | 35 | 132.088 | 34963 | 31494 | 3469 | 552939 | 26 | 0 | 1 | 6 |

| Comparison | Calls | Time | Uncached | Total tokens |
|---|---|---|---|---|
| cli vs plain | +2.9% | +6.4% | +3.5% | +2.4% |
| mcp vs plain | +29.4% | +11.7% | +20.1% | +30.0% |
| mcp vs cli | +25.7% | +5.0% | +16.0% | +26.9% |
| integrated vs plain | +2.9% | +7.0% | +12.3% | +5.5% |

## Three compatibility tasks

| Workflow | calls | seconds | uncached | fresh | output | total | shell | mcp | applied | passed |
|---|---|---|---|---|---|---|---|---|---|---|
| plain | 23 | 82.4 | 15237 | 13041 | 2196 | 367420 | 16 | 0 | 0 | 3 |
| cli | 24 | 78.261 | 17146 | 15094 | 2052 | 383592 | 17 | 0 | 2 | 3 |
| mcp | 23 | 78.44 | 17933 | 15875 | 2058 | 369003 | 15 | 11 | 2 | 3 |
| integrated | 24 | 93.804 | 17744 | 15206 | 2538 | 389513 | 19 | 0 | 2 | 3 |

| Comparison | Calls | Time | Uncached | Total tokens |
|---|---|---|---|---|
| cli vs plain | +4.3% | -5.0% | +12.5% | +4.4% |
| mcp vs plain | +0.0% | -4.8% | +17.7% | +0.4% |
| mcp vs cli | -4.2% | +0.2% | +4.6% | -3.8% |
| integrated vs plain | +4.3% | +13.8% | +16.5% | +6.0% |

## All nine tasks

| Workflow | calls | seconds | uncached | fresh | output | total | shell | mcp | applied | passed |
|---|---|---|---|---|---|---|---|---|---|---|
| plain | 57 | 205.864 | 46360 | 41050 | 5310 | 891435 | 38 | 0 | 0 | 9 |
| cli | 59 | 209.6 | 49373 | 44075 | 5298 | 920199 | 42 | 0 | 4 | 9 |
| mcp | 67 | 216.32 | 55327 | 49824 | 5503 | 1050168 | 35 | 19 | 2 | 9 |
| integrated | 59 | 225.892 | 52707 | 46700 | 6007 | 942452 | 45 | 0 | 3 | 9 |

| Comparison | Calls | Time | Uncached | Total tokens |
|---|---|---|---|---|
| cli vs plain | +3.5% | +1.8% | +6.5% | +3.2% |
| mcp vs plain | +17.5% | +5.1% | +19.3% | +17.8% |
| mcp vs cli | +13.6% | +3.2% | +12.1% | +14.1% |
| integrated vs plain | +3.5% | +9.7% | +13.7% | +5.7% |

## Individual runs

| Task | Workflow | Calls | Seconds | Uncached | Shell | MCP | Help | Applied | Passed |
|---|---|---|---|---|---|---|---|---|---|
| rates | plain | 5 | 16.762 | 5904 | 3 | 0 | 0 | false | true |
| rates | cli | 6 | 23.368 | 6330 | 4 | 0 | 1 | false | true |
| rates | mcp | 6 | 21.328 | 5866 | 4 | 1 | 0 | false | true |
| rates | integrated | 5 | 18.098 | 6277 | 3 | 0 | 0 | false | true |
| scores | plain | 6 | 22.017 | 4757 | 4 | 0 | 0 | false | true |
| scores | cli | 5 | 18.409 | 5606 | 3 | 0 | 1 | false | true |
| scores | mcp | 8 | 24.952 | 6810 | 4 | 1 | 0 | false | true |
| scores | integrated | 5 | 19.15 | 4252 | 3 | 0 | 0 | false | true |
| match | plain | 6 | 20.575 | 3865 | 4 | 0 | 0 | false | true |
| match | cli | 6 | 23.509 | 6522 | 4 | 0 | 1 | true | true |
| match | mcp | 8 | 24.55 | 6099 | 3 | 2 | 0 | false | true |
| match | integrated | 6 | 22.085 | 7692 | 5 | 0 | 0 | false | true |
| crew | plain | 5 | 14.765 | 4001 | 3 | 0 | 0 | false | true |
| crew | cli | 6 | 18.625 | 5709 | 4 | 0 | 1 | false | true |
| crew | mcp | 7 | 19.769 | 6077 | 3 | 1 | 0 | false | true |
| crew | integrated | 5 | 16.145 | 6325 | 3 | 0 | 0 | false | true |
| team | plain | 6 | 26.309 | 6417 | 4 | 0 | 0 | false | true |
| team | cli | 5 | 21.193 | 3650 | 3 | 0 | 1 | false | true |
| team | mcp | 8 | 24.783 | 6333 | 3 | 2 | 0 | false | true |
| team | integrated | 8 | 32.501 | 6341 | 7 | 0 | 0 | false | true |
| index | plain | 6 | 23.036 | 6179 | 4 | 0 | 0 | false | true |
| index | cli | 7 | 26.235 | 4410 | 7 | 0 | 1 | true | true |
| index | mcp | 7 | 22.498 | 6209 | 3 | 1 | 0 | false | true |
| index | integrated | 6 | 24.109 | 4076 | 5 | 0 | 0 | true | true |
| seed-team | plain | 9 | 31.622 | 6156 | 6 | 0 | 0 | false | true |
| seed-team | cli | 10 | 32.75 | 5253 | 7 | 0 | 1 | false | true |
| seed-team | mcp | 8 | 23.349 | 6891 | 5 | 2 | 0 | false | true |
| seed-team | integrated | 10 | 42.902 | 7288 | 9 | 0 | 0 | false | true |
| seed-scores | plain | 6 | 20.118 | 4476 | 4 | 0 | 0 | false | true |
| seed-scores | cli | 7 | 22.991 | 7150 | 5 | 0 | 1 | true | true |
| seed-scores | mcp | 7 | 26.792 | 5299 | 5 | 2 | 0 | true | true |
| seed-scores | integrated | 7 | 25.793 | 5202 | 4 | 0 | 0 | true | true |
| seed-match | plain | 8 | 30.66 | 4605 | 6 | 0 | 0 | false | true |
| seed-match | cli | 7 | 22.52 | 4743 | 5 | 0 | 1 | true | true |
| seed-match | mcp | 8 | 28.299 | 5743 | 5 | 7 | 0 | true | true |
| seed-match | integrated | 7 | 25.109 | 5254 | 6 | 0 | 0 | true | true |
