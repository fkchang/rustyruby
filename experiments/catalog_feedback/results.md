# Compiler feedback experiment

[Protocol](README.md) · [Session counts](results.jsonl)

Fresh is input minus cached input. Uncached adds output to fresh input. Times are session seconds.

| Metric | Old | New | Change |
|---|---:|---:|---:|
| seconds | 136.335 | 120.84 | -11.4% |
| compile_failures | 5 | 0 | -100.0% |
| tokens | 505983 | 393957 | -22.1% |
| fresh | 26577 | 34486 | +29.8% |
| output | 3260 | 2678 | -17.9% |
| uncached | 29837 | 37164 | +24.6% |
| commands | 21 | 14 | -33.3% |

## Tasks with catalog notes

| Metric | Old | New | Change |
|---|---:|---:|---:|
| seconds | 78.718 | 60.63 | -23.0% |
| compile_failures | 5 | 0 | -100.0% |
| tokens | 308018 | 214281 | -30.4% |
| fresh | 14912 | 14210 | -4.7% |
| output | 1985 | 1421 | -28.4% |
| uncached | 16897 | 15631 | -7.5% |
| commands | 14 | 8 | -42.9% |

## Pairs

Each cell shows old / new. Pass requires a successful visible check, clean withheld replay and uncached suite.

| Task | Compile failures | Seconds | Tokens | Uncached | Pass |
|---|---:|---:|---:|---:|---|
| rates | 0 / 0 | 19.186 / 17.477 | 60562 / 60322 | 5473 / 11050 | true / true |
| scores | 3 / 0 | 29.658 / 22.85 | 106780 / 78916 | 6196 / 6772 | true / true |
| match | 1 / 0 | 23.84 / 16.583 | 92912 / 59238 | 6381 / 5038 | true / true |
| crew | 0 / 0 | 16.394 / 17.555 | 59765 / 58813 | 3117 / 4842 | true / true |
| team | 0 / 0 | 22.037 / 25.178 | 77638 / 60541 | 4350 / 5641 | true / true |
| index | 1 / 0 | 25.22 / 21.197 | 108326 / 76127 | 4320 / 3821 | true / true |
