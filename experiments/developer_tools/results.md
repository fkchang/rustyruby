# Matched developer tools study

[Protocol](README.md) · [Receipts](results.jsonl)

Fresh excludes cached input. Uncached adds output. Calls count completed model responses.

## All application requests

| Measure | Main | Candidate | Change |
|---|---:|---:|---:|
| model_calls | 111 | 114 | +2.7% |
| seconds | 424.163 | 432.542 | +2.0% |
| fresh | 128884 | 135940 | +5.5% |
| output_tokens | 10903 | 11286 | +3.5% |
| uncached | 139787 | 147226 | +5.3% |
| total | 1842878 | 1930314 | +4.7% |
| commands | 77 | 79 | +2.6% |
| failures | 16 | 3 | -81.2% |
| behavior_failures | 0 | 5 | — |
| passed | 18 | 18 | — |

## Ordinary edits

| Measure | Main | Candidate | Change |
|---|---:|---:|---:|
| model_calls | 68 | 66 | -2.9% |
| seconds | 259.77 | 254.143 | -2.2% |
| fresh | 81021 | 83521 | +3.1% |
| output_tokens | 6549 | 6482 | -1.0% |
| uncached | 87570 | 90003 | +2.8% |
| total | 1105552 | 1084513 | -1.9% |
| commands | 43 | 43 | +0.0% |
| failures | 2 | 0 | -100.0% |
| behavior_failures | 0 | 0 | — |
| passed | 12 | 12 | — |

## Compatibility probes

| Measure | Main | Candidate | Change |
|---|---:|---:|---:|
| model_calls | 43 | 48 | +11.6% |
| seconds | 164.393 | 178.399 | +8.5% |
| fresh | 47863 | 52419 | +9.5% |
| output_tokens | 4354 | 4804 | +10.3% |
| uncached | 52217 | 57223 | +9.6% |
| total | 737326 | 845801 | +14.7% |
| commands | 34 | 36 | +5.9% |
| failures | 14 | 3 | -78.6% |
| behavior_failures | 0 | 5 | — |
| passed | 6 | 6 | — |

## Targeted exercises

| Measure | Main | Candidate | Change |
|---|---:|---:|---:|
| model_calls | 26 | 43 | +65.4% |
| seconds | 79.447 | 130.04 | +63.7% |
| fresh | 37697 | 41858 | +11.0% |
| output_tokens | 1577 | 2776 | +76.0% |
| uncached | 39274 | 44634 | +13.6% |
| total | 408982 | 698494 | +70.8% |
| commands | 21 | 36 | +71.4% |
| passed | 4 | 6 | — |

## By request

Main / candidate. Each task appears twice per workflow.

| Request | Calls | Seconds | Uncached | Failures | Passed |
|---|---:|---:|---:|---:|---:|
| rates | 10 / 10 | 38.454 / 35.147 | 13395 / 14707 | 0 / 0 | 2 / 2 |
| scores | 12 / 12 | 49.07 / 48.422 | 15797 / 16729 | 0 / 0 | 2 / 2 |
| match | 11 / 13 | 41.365 / 45.041 | 14931 / 15992 | 0 / 0 | 2 / 2 |
| crew | 11 / 10 | 36.482 / 40.079 | 14006 / 14499 | 0 / 0 | 2 / 2 |
| team | 11 / 11 | 44.108 / 45.145 | 14389 / 14485 | 0 / 0 | 2 / 2 |
| index | 13 / 10 | 50.291 / 40.309 | 15052 / 13591 | 2 / 0 | 2 / 2 |
| seed-team | 14 / 17 | 60.291 / 58.833 | 17392 / 19427 | 4 / 1 | 2 / 2 |
| seed-scores | 11 / 15 | 42.573 / 55.089 | 17109 / 18083 | 2 / 0 | 2 / 2 |
| seed-match | 18 / 16 | 61.529 / 64.477 | 17716 / 19713 | 8 / 2 | 2 / 2 |
| source | 6 / 8 | 18.543 / 25.571 | 11723 / 14420 | — | 2 / 2 |
| property | 9 / 8 | 24.545 / 23.501 | 11653 / 11749 | — | 0 / 2 |
| budget | 11 / 27 | 36.359 / 80.968 | 15898 / 18465 | — | 2 / 2 |

## Repetitions

## Application round 1

| Measure | Main | Candidate | Change |
|---|---:|---:|---:|
| model_calls | 50 | 58 | +16.0% |
| seconds | 199.121 | 205.256 | +3.1% |
| fresh | 63151 | 68983 | +9.2% |
| output_tokens | 5254 | 5143 | -2.1% |
| uncached | 68405 | 74126 | +8.4% |
| total | 817693 | 987340 | +20.7% |
| commands | 35 | 40 | +14.3% |
| failures | 5 | 1 | -80.0% |
| behavior_failures | 0 | 4 | — |
| passed | 9 | 9 | — |

## Application round 2

| Measure | Main | Candidate | Change |
|---|---:|---:|---:|
| model_calls | 61 | 56 | -8.2% |
| seconds | 225.042 | 227.286 | +1.0% |
| fresh | 65733 | 66957 | +1.9% |
| output_tokens | 5649 | 6143 | +8.7% |
| uncached | 71382 | 73100 | +2.4% |
| total | 1025185 | 942974 | -8.0% |
| commands | 42 | 39 | -7.1% |
| failures | 11 | 2 | -81.8% |
| behavior_failures | 0 | 1 | — |
| passed | 9 | 9 | — |
