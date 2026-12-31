# Paired Codex results

Map generation and prompt preparation took 3.183 seconds total across 20 mapped runs, included below.

## All tasks

Passed 18/20 without the map and 20/20 with it.

| Measure | Plain total | Map total | Change | Median paired change | Map lower |
|---|---:|---:|---:|---:|---:|
| seconds | 150.104 | 125.693 | -16.3% | -17.5% | 17 |
| tokens | 789652 | 632974 | -19.8% | -31.2% | 12 |
| uncached | 60111 | 69949 | +16.4% | +6.7% | 5 |
| input_tokens | 787391 | 631162 | -19.8% | -31.2% | 12 |
| cached_input_tokens | 729541 | 563025 | -22.8% | -32.1% | 15 |
| output_tokens | 2261 | 1812 | -19.9% | -15.3% | 17 |
| reads | 36 | 24 | -33.3% | -50.0% | 12 |

* seconds 95% paired bootstrap interval for total change [-22.8%, -9.4%]
* tokens 95% paired bootstrap interval for total change [-26.3%, -12.6%]
* uncached 95% paired bootstrap interval for total change [-3.8%, +41.7%]

## Navigation

Passed 8/8 without the map and 8/8 with it.

| Measure | Plain total | Map total | Change | Median paired change | Map lower |
|---|---:|---:|---:|---:|---:|
| seconds | 59.653 | 51.522 | -13.6% | -15.5% | 6 |
| tokens | 324133 | 273728 | -15.6% | -14.9% | 4 |
| uncached | 23978 | 32053 | +33.7% | +15.0% | 1 |
| input_tokens | 323328 | 273038 | -15.6% | -14.9% | 4 |
| cached_input_tokens | 300155 | 241675 | -19.5% | -18.8% | 6 |
| output_tokens | 805 | 690 | -14.3% | -7.5% | 5 |
| reads | 15 | 11 | -26.7% | -25.0% | 4 |

* seconds 95% paired bootstrap interval for total change [-23.9%, -1.0%]
* tokens 95% paired bootstrap interval for total change [-27.5%, -2.6%]
* uncached 95% paired bootstrap interval for total change [+9.9%, +73.7%]

## Edits

Passed 10/12 without the map and 12/12 with it.

| Measure | Plain total | Map total | Change | Median paired change | Map lower |
|---|---:|---:|---:|---:|---:|
| seconds | 90.451 | 74.171 | -18.0% | -17.5% | 11 |
| tokens | 465519 | 359246 | -22.8% | -31.5% | 8 |
| uncached | 36133 | 37896 | +4.9% | +4.8% | 4 |
| input_tokens | 464063 | 358124 | -22.8% | -31.5% | 8 |
| cached_input_tokens | 429386 | 321350 | -25.2% | -32.4% | 9 |
| output_tokens | 1456 | 1122 | -22.9% | -16.9% | 12 |
| reads | 21 | 13 | -38.1% | -50.0% | 8 |

* seconds 95% paired bootstrap interval for total change [-26.4%, -10.3%]
* tokens 95% paired bootstrap interval for total change [-30.0%, -14.0%]
* uncached 95% paired bootstrap interval for total change [-21.9%, +41.5%]

## Order check

| First condition | Pairs | Time change | Token change | Uncached + output change |
|---|---:|---:|---:|---:|
| plain | 10 | -14.9% | -20.7% | +5.8% |
| map | 10 | -17.5% | -19.1% | +28.4% |

## Per task

Pairs are plain / map. See [task definitions](cases.rb) and [protocol](README.md).

| ID | First | Seconds | Tokens | Uncached + output | Shell calls | Correct |
|---|---|---:|---:|---:|---:|---|
| N1 | plain | 6.576 / 5.935 | 28112 / 28359 | 3871 / 3991 | 1 / 1 | true / true |
| N2 | map | 7.739 / 5.677 | 42204 / 28264 | 3956 / 3889 | 2 / 1 | true / true |
| N3 | plain | 8.344 / 5.849 | 42580 / 28874 | 4284 / 4324 | 2 / 1 | true / true |
| N4 | map | 6.567 / 7.937 | 42146 / 42858 | 1876 / 4166 | 2 / 2 | true / true |
| N5 | plain | 7.73 / 7.347 | 42143 / 43852 | 3966 / 4539 | 2 / 2 | true / true |
| N6 | map | 7.59 / 5.251 | 42136 / 29225 | 1894 / 4424 | 2 / 1 | true / true |
| N7 | plain | 6.349 / 6.621 | 42087 / 28873 | 1964 / 2268 | 2 / 1 | true / true |
| N8 | map | 8.758 / 6.905 | 42725 / 43423 | 2167 / 4452 | 2 / 2 | true / true |
| E1 | plain | 6.105 / 5.466 | 28262 / 28323 | 1967 / 3943 | 1 / 1 | true / true |
| E2 | map | 7.862 / 7.583 | 42363 / 43035 | 4160 / 4317 | 2 / 2 | true / true |
| E3 | plain | 7.647 / 6.429 | 42460 / 28956 | 2061 / 4381 | 2 / 1 | true / true |
| E4 | map | 9.941 / 5.167 | 42292 / 28573 | 1971 / 4083 | 2 / 1 | false / true |
| E5 | plain | 7.878 / 6.319 | 42172 / 29087 | 3961 / 4260 | 2 / 1 | true / true |
| E6 | map | 6.405 / 6.573 | 28014 / 28915 | 3769 / 2302 | 1 / 1 | true / true |
| E7 | plain | 5.786 / 5.637 | 28089 / 28326 | 3835 / 1897 | 1 / 1 | true / true |
| E8 | map | 8.131 / 6.399 | 42354 / 29084 | 4104 / 2210 | 2 / 1 | true / true |
| E9 | plain | 7.754 / 6.169 | 42014 / 28306 | 1807 / 1865 | 2 / 1 | true / true |
| E10 | map | 6.899 / 6.257 | 42266 / 28585 | 1931 / 2043 | 2 / 1 | true / true |
| E11 | plain | 7.958 / 5.626 | 42576 / 28936 | 4211 / 2304 | 2 / 1 | false / true |
| E12 | map | 8.085 / 6.546 | 42657 / 29120 | 2356 / 4291 | 2 / 1 | true / true |
