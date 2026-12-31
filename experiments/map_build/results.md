# Build and repair results

[Protocol and limitations](README.md) · [Session counts](results.jsonl)

Fresh means uncached input. Uncached includes output. First and public count visible checks. Final counts clean replays with held-out tests.

| Condition | Seconds | Tokens | Fresh | Output | Uncached | Commands | First | Public | Final |
|---|---|---|---|---|---|---|---|---|---|
| plain | 125.603 | 478537 | 26031 | 3223 | 29254 | 23 | 3 | 6 | 6 |
| full | 112.336 | 410071 | 26875 | 2826 | 29701 | 19 | 3 | 6 | 6 |
| compact | 112.161 | 406212 | 21858 | 2899 | 24757 | 19 | 3 | 6 | 6 |
| focus | 115.305 | 388677 | 18854 | 3019 | 21873 | 18 | 3 | 6 | 6 |

## Change from plain

| Condition | Seconds | Tokens | Fresh | Output | Uncached | Commands |
|---|---|---|---|---|---|---|
| full | -10.6% | -14.3% | +3.2% | -12.3% | +1.5% | -17.4% |
| compact | -10.7% | -15.1% | -16.0% | -10.1% | -15.4% | -17.4% |
| focus | -8.2% | -18.8% | -27.6% | -6.3% | -25.2% | -21.7% |

## Change from full

| Condition | Seconds | Tokens | Fresh | Output | Uncached | Commands |
|---|---|---|---|---|---|---|
| plain | +11.8% | +16.7% | -3.1% | +14.0% | -1.5% | +21.1% |
| compact | -0.2% | -0.9% | -18.7% | +2.6% | -16.6% | +0.0% |
| focus | +2.6% | -5.2% | -29.8% | +6.8% | -26.4% | -5.3% |

## Individual runs

Times include preparing initial context and all agent commands. The harness counts command events, including shell pipelines as one.

| Task | Condition | Bytes | Seconds | Tokens | Fresh | Output | Commands | Checks | Final |
|---|---|---|---|---|---|---|---|---|---|
| rates | plain | 0 | 19.836 | 73559 | 4698 | 380 | 3 | pass | true |
| rates | full | 1759 | 15.306 | 60621 | 2884 | 346 | 2 | pass | true |
| rates | compact | 464 | 14.646 | 43980 | 4388 | 329 | 2 | pass | true |
| rates | focus | 108 | 13.822 | 43612 | 2228 | 321 | 2 | pass | true |
| scores | plain | 0 | 29.263 | 90889 | 5404 | 840 | 5 | compile failed, compile failed, pass | true |
| scores | full | 515 | 23.615 | 76816 | 5611 | 690 | 4 | compile failed, pass | true |
| scores | compact | 116 | 23.779 | 76442 | 3509 | 676 | 4 | compile failed, pass | true |
| scores | focus | 93 | 27.745 | 91307 | 5392 | 872 | 5 | compile failed, compile failed, pass | true |
| match | plain | 0 | 21.9 | 91228 | 3253 | 564 | 5 | compile failed, compile failed, pass | true |
| match | full | 475 | 19.459 | 76048 | 5308 | 542 | 4 | compile failed, pass | true |
| match | compact | 107 | 21.345 | 74716 | 2799 | 542 | 4 | compile failed, compile failed, pass | true |
| match | focus | 102 | 20.522 | 74773 | 2815 | 559 | 3 | compile failed, pass | true |
| crew | plain | 0 | 16.676 | 73239 | 4557 | 350 | 3 | pass | true |
| crew | full | 912 | 13.984 | 44263 | 2449 | 258 | 2 | pass | true |
| crew | compact | 194 | 13.893 | 59947 | 2819 | 300 | 2 | pass | true |
| crew | focus | 154 | 13.642 | 44657 | 2739 | 322 | 2 | pass | true |
| team | plain | 0 | 19.941 | 75121 | 5179 | 583 | 3 | pass | true |
| team | full | 1155 | 19.28 | 61159 | 5323 | 488 | 3 | pass | true |
| team | compact | 319 | 20.447 | 76101 | 5289 | 583 | 3 | pass | true |
| team | focus | 232 | 18.853 | 59760 | 2763 | 498 | 2 | pass | true |
| index | plain | 0 | 17.987 | 74501 | 2940 | 506 | 4 | compile failed, pass | true |
| index | full | 430 | 20.692 | 91164 | 5300 | 502 | 4 | compile failed, pass | true |
| index | compact | 107 | 18.051 | 75026 | 3054 | 469 | 4 | compile failed, pass | true |
| index | focus | 99 | 20.721 | 74568 | 2917 | 447 | 4 | compile failed, pass | true |
