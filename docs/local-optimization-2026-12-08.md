# Local optimization verification: MoonJMES 0.1.41

> This file records the local stage before upload. The subsequent publication is recorded in [acceptance evidence](acceptance.md).

Date: 2026-12-08. This is the local stage before upload; acceptance.md records subsequent publication.

Expression-reference keys use one result-array allocation. Eager evaluation order, errors, stable ties and work/resource charges are unchanged.

Code commit: `860d559a1b898805434bc627f6aa0ab63d84de89`. Baseline: `118d8db578df055b408489b7f1ccef564ea75be3`.

All 870 exact baseline comparisons passed. Debug and Release each passed 144 units, 892 pinned official cases, 81 adversarial checks with 256 grammar mutations, 20,625 equality queries, 8,207 composition queries, 40,608 work-budget probes and 640 numeric checks. All complete verification, API-signature and code-archive extraction checks passed.

The first complete run was blocked only while downloading pinned official vectors. The retry used preserved cached vectors, verified against their pinned SHA-256, and reran the complete verification successfully. These are newly executed checks, not earlier test results.

## Release measurements

Node.js v24.14.0; Intel(R) Core(TM) i9-14900HX. Parsed data and compiled expressions, startup and parsing excluded; 1,000 warmups and 31 alternating batches. Milliseconds per search.

| Workload | Batch size | Baseline ms | Candidate ms | Change |
| --- | ---: | ---: | ---: | ---: |
| min-by-rank--8 | 1000 | 0.001788100 | 0.001470300 | -17.77% |
| min-by-rank--3000 | 12 | 0.492025000 | 0.381841667 | -22.39% |
| max-by-rank--3000 | 12 | 0.487108333 | 0.381416667 | -21.70% |
| sort-by-rank--3000 | 12 | 1.726833333 | 1.451866667 | -15.92% |
| sort-by-name--3000 | 12 | 3.985750000 | 4.010808333 | +0.63% |

No general string-sorting speedup is claimed; the string-key control was essentially unchanged. Raw samples, input hashes and runnable drivers are preserved in workspace round `优化验证-20261208-101521`. From that directory run `node measure.mjs moonbit-jmespath --final` and `node regression.mjs moonbit-jmespath` after building both release CLIs.

Code archive: 130 files, SHA-256 `df885c9572e3fbb0a028b3a0ef24e35032e6e6b944ef3bd7cfd7c555c9029aa8`. The source-matched archive was copied outside the checkout before adding this record; later documentation commits produce different release ZIP bytes.

The configured DeepSeek helper was unavailable. No helper suggestions or test results are claimed for this round.
