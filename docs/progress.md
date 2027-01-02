# moonbit-jmespath 0.1.80

Published on 2027-01-02. Measure nested single-element JSON arrays iteratively while preserving size and depth limits.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.79

Published on 2027-01-02. Scan wide JSON object keys in eight-unit blocks during compact size accounting.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.78

Published on 2026-12-30. Speed up Unicode string reversal while preserving surrogate pairs and work budgets.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.77

Published on 2026-12-27. Reduce JSON traversal and evaluation overhead on wide inputs, filters and sorting.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.76

Published on 2026-12-26. Compare singleton string arrays directly in contains, preserving UTF-16 work charges.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.75

Published on 2026-12-26. Compare singleton numeric array needles directly while retaining exact evaluation charges.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.74

Published on 2026-12-26. Scan empty array and object membership within the remaining evaluation budget.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.73

Published on 2026-12-26. Batch wide object merges when both budgets cover every key, charging results only for distinct additions.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.72

Published on 2026-12-26. Optimize one-key object membership, numeric extrema and reversing strings with ASCII suffixes.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.71

Published on 2026-12-26. Bound boolean and null membership scans by the available step budget and charge only for visited elements.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.70

Published on 2026-12-26. Charge two steps together per visited array item for boolean and null membership checks.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.69

Published on 2026-12-25. Batch numeric array membership accounting within the remaining step budget.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.68

Published on 2026-12-24. Avoid duplicate JSON size traversal for projections and filters that only select from validated input.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.67

Published on 2026-12-24. Measure wide JSON containers with bounded recursive traversal while retaining the iterative path for small roots.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.66

Published on 2026-12-22. Accumulate JSON string and object-key size estimates while preserving bounded early failure and diagnostic order.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.65

Published on 2026-12-20. Reserve bounded capacity for multi-field object results while retaining per-entry evaluation and work and result budgets.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.64

Published on 2026-12-20. Optimize numeric field filters and nested projections while preserving query budgets.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.63

Published on 2026-12-19. MoonJMES reduces the cost of nested field access, array projections, sorting and selecting extrema by key. Numeric validation and size accounting avoid redundant work without changing query limits.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.62

Published on 2026-12-19. MoonJMES avoids redundant traversals for direct selections and reduces work in field mapping, filters, merges and string operations while retaining work and result budgets.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.61

Published on 2026-12-19. Specialize stable sort and sort_by while preserving numeric representations, Unicode order, and exact work budgets.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.60

Published on 2026-12-19. Compile ASCII expressions with a bounded direct lexer; preserve Unicode, diagnostics, and JSON string limits.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.59

Published on 2026-12-18. MoonJMES parser, evaluator, ordering, and JSON safety paths avoid repeated work and excess allocation while preserving the documented resource limits and error behavior. Three independent paired JS Release runs observed lower median time on sort-array and parse-json with identical output; contains-object was treated as a neutral control.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.58

Published on 2026-12-16. Single-member object contains queries avoid repeated equality iterator allocation while retaining the original work charges and fallback paths. Three independent local JS Release pairs on the 30000-object fixture observed lower time with identical output.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.57

Published on 2026-12-16. Numeric extrema and ordering evaluation avoid repeated dispatch while preserving work and result budgets. Independent budget probes matched the preceding release, including empty projection allocation and literal step limits. Three paired local JS Release tests on numeric max retained lower median time with identical output.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.56

Published on 2026-12-15. This release reduces overhead in numeric array sorting and JSON text preflight. Independent paired JS Release comparisons on selected fixtures found lower median execution times, with identical outputs. Targeted probes matched the previous release for result and work budget errors, large allocations, and flatten input reads.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.55

Published on 2026-12-15. Slice evaluation reserves the normalized slot count up to the remaining result budget. It retains the original per-item charges and output ownership. Five local JS Release pairs on the 90000-item fixture observed about 10% and 6% lower paired median search time for forward and reverse step-two slices.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.54

Published on 2026-12-14. Compact CLI search serializes the result after the same compact budget check already performed by search_json. Pretty formatting still applies its own indentation-aware budget. A local same-process microbenchmark of search plus rendering on a 400-item document observed 1.073 to 0.982 ms median with a fixed old-then-new order; the result is specific to that input and protocol.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.53

Published on 2026-12-14. JSON text preflight scans string bodies directly and skips escaped pairs while preserving text, token, nesting and string-token guards. Local ten-group Release core medians changed from 7.6830 to 6.8629 ms on parse-large and from 6.596 to 5.227 ms on parse-strings. A/A ratios were about 0.984 and 0.986. Boundary and CLI parity checks passed; these measurements apply only to the recorded inputs.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.52

Published on 2026-12-13. Join validates and writes strings in one pass while preserving work ticks, type errors and output limits. On the local many-short-parts core benchmark, 15 alternating pairs changed the median from 2.88465 to 2.723125 ms per operation. The A/A ratio was 0.9808, and large-part and Unicode controls showed no material gain; this is an input-specific measurement.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.51

Published on 2026-12-12. Search batch measures each result once and adds a precomputed fixed response-envelope cost. In a local repeated-query batch of 2000 requests, the six paired median timings changed from 1.4613 to 1.2785 ms. Exact budget and CLI parity cases passed; this result is input-specific.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.50

Published on 2026-12-12. Within one batch, reuse up to two compiled expressions of at most 1024 UTF-16 units each. Per-query evaluation state, response budgets and error isolation remain independent. On a local release JS workload of 40 batches of 400 alternating requests, median elapsed time fell from 43.58 to 22.87 ms. Single-query and three-query controls changed by +1.23% and -1.42%. These observations apply only to these samples.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.49

Published on 2026-12-11. Array contains with null or boolean needles now compares each visited JSON scalar directly, retaining exactly two work ticks per visited item and unchanged budget boundaries. Other needle types retain the generic equality path. Six paired process medians for null misses changed from about 55.38 to 47.69 ms (about 13.9% less time) on the recorded representative input; the unchanged array-needle control also varied by about 5.8%, so no general or CLI speedup is claimed.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.48

Published on 2026-12-11. Array contains with a numeric needle compares numeric elements directly instead of using a temporary equality-frame stack. Each visited element still performs the original contains tick and equality-entry tick before comparison; mixed types, negative zero, success and max_steps exhaustion retain their behavior. String and container needles retain the generic equality path. The recorded numeric-tail core batch median changed from about 87.9731 to 64.0586 ms, with no general or CLI speedup claimed.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.47

Published on 2026-12-10. String length scans an ASCII prefix directly and charges its scalar count once, then resumes the original Unicode-scalar iterator at the first non-ASCII UTF-16 position. Empty, non-BMP and mixed strings retain their results, and minimum successful max_steps boundaries remain unchanged. This targets repeated ASCII-prefix length evaluation; it does not establish a general or CLI speedup.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.46

Published on 2026-12-09. String ordering resumes its Unicode-scalar iterators at the first non-ASCII UTF-16 position after charging the already-scanned ASCII prefix once. Every preceding unit is ASCII, so the suffix view begins at a valid scalar boundary. ASCII fast paths, stable ordering and total success/exhaustion work charges are preserved. The five-run common-prefix benchmark uses 512 strings with a shared 512-unit ASCII prefix and max_steps=50000000; core median changes from about 26.0004 to 6.9963 ms. This pathological repeated-prefix result is not a general string-comparison or CLI speedup.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.45

Published on 2026-12-09. String ordering compares ASCII prefixes directly by UTF-16 units and returns on an ASCII difference or completed ASCII prefix. Encountering non-ASCII retains the original Unicode-scalar iterator. Successful and exhausted logical work budgets remain equal to the baseline; fast-path charges are settled in bulk within one comparison. This is a targeted core optimization, not a universal CLI speedup.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.44

Published on 2026-12-09. Average overflow recovery retains operands that would lose subnormal bits during scaling, merges expansions safely and corrects quotient rounding. Ordinary finite sums and overflow recovery without tiny operands retain their prior paths and work charges. Additional compensation visits consume max_steps. The reproduced zero-result defect and the known double-rounding case are fixed. Independent exact-rational comparisons over 512 successful CLI requests introduced no new baseline-correct/candidate-wrong cases; some pre-existing precision discrepancies remain. This release does not promise correctly rounded averages for all binary64 inputs or a speedup.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.43

Published on 2026-12-08. Empty-array and empty-object equality skips traversal frames when there are no children. Nested traversal order, input ownership and exact evaluation budgets are unchanged. The representative 3000-record query creates 0 equality frames instead of 6000 and preserves its result. All 256 successful differential cases matched independent expectations; 11 exact work-budget boundaries were preserved. Core-only measurements do not imply a universal CLI speedup.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.42

Published on 2026-12-08. Removed 290 ordinary explanatory comments while preserving implementation tokens, API documentation and semantic markers. Only necessary version metadata changed. One adjacent blank line left by comment removal was also deleted.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.41

Published on 2026-12-08. Expression-reference key evaluation allocates its result array once. Eager errors, stable ties and exact work budgets are preserved. All 870 local baseline comparisons matched 0.1.40.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.40

Published on 2026-12-07. Function argument evaluation allocates the result array once and preserves eager evaluation order, errors and resource charges. All 125 local baseline comparisons matched 0.1.39.
See [acceptance evidence](acceptance.md).

# 本地候选 0.1.40

2026-12-07 完成本地测量、回归和离线包预检。代码提交为 d0b0bcc4d978b2cf4c2844f011e7b6047109bd90。见 [本轮验证记录](local-optimization-2026-12-07.md)。远端上一发布版本为 0.1.39。

# moonbit-jmespath 0.1.39

Published on 2026-12-07. JSON preflight counts UTF-16 units directly and only scans for number normalization after finding a possible long numeric token. The release matched 635 valid and malformed text comparisons against 0.1.38.
See [acceptance evidence](acceptance.md).

# moonbit-jmespath 0.1.38

Published on 2026-12-07. Git blob metadata and payload reads are now batched during archive verification. On the exact 0.1.37 ZIP, seven local audits per implementation had median times of 19.511 and 0.825 seconds. Regression tests cover duplicate blob IDs, binary payloads and malformed response framing.
See [acceptance evidence](acceptance.md).

# Project status and handoff

## Current state (2026-12-06)

Mooncakes **0.1.37** is published from `51fcf54`, which passed complete local
and [Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47630735281)
verification. Independent prefix/suffix budget checks now cover 40,608
probes per mode and 46 model counters; all earlier expectations remain.
Three public-API units and the registry fixture verify Unicode, long
strings, precise work, error locations and recovery.

Each mode passed 142 units, 892 official cases, 81 adversarial checks with
256 mutations, 40,608 budget probes with 584 neighbors and 640 numeric
checks with 18 neighbors. All 55 budget-tool, three numeric-tool and seven
registry-tool Node.js tests and 57 standard release workloads passed.
CI passed all 24 Python audit tests; local Windows passed 23 with one
OS-permission skip.

Formal publication returned 200 OK. The audited 128-file ZIP passed complete
independent extraction checks. A fresh exact-version consumer verified
every installed byte and both API fixture modes. Evaluator semantics,
work fees and production CLI options are unchanged; no new runtime defect
or performance improvement is claimed.
[Candidate and release status](acceptance.md#prefix-and-suffix-work-budget-verification-0137).

## Earlier release (0.1.36)

Mooncakes **0.1.36** is published from `628448c`, which passed complete local
and [Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47628347120)
verification. Independent join budget verification now covers 34,350 probes
and 38 model counters per mode, preserving every earlier probe. Two public
API units check that model limits do not restrict valid library outputs,
and verify the real inclusive intermediate-size limit/error priority.

Each mode passed 139 units, 892 official cases, 81 adversarial checks with
256 mutations, 34,350 budget probes with 518 neighbors and 640 numeric
checks with 18 neighbors. All 47 budget-tool, three numeric-tool and seven
registry-tool Node.js tests and 57 standard release workloads passed.
CI passed all 24 Python audit tests; local Windows passed 23 with one
OS-permission skip.

Formal publication returned 200 OK. The audited 127-file ZIP passed complete
independent extraction checks. A fresh exact-version consumer verified every
installed byte and both public API modes, including outputs above the model
domain and the real 16Mi intermediate boundary. Evaluator semantics and
production CLI options are unchanged; no new runtime defect or performance
gain is claimed.
[Candidate and release status](acceptance.md#independent-join-work-and-size-boundary-verification-0136).

## Earlier release (0.1.35)

Mooncakes **0.1.35** is published from `08f2d55`, which passed complete local
and [Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47626042930)
verification. It charges non-string to_string serialization before output
allocation, fixing reproduced escaped-alias batch heap exhaustion. It also
reduces join allocations with unchanged join fees and error priority.

Each mode passed 137 units, 892 official cases, 81 adversarial checks with
256 mutations, 28,110 work-budget probes with 458 neighbors and 640 numeric
checks with 18 neighbors. All 40 budget-tool, three numeric-tool and seven
registry-tool Node.js tests and 57 standard release workloads passed.
CI passed all 24 Python audit tests; local Windows passed 23 with one
OS-permission skip.

Formal publication returned 200 OK. The audited 126-file ZIP passed complete
independent extraction checks. A fresh exact-version consumer verified every
installed byte and both API fixture modes, including the original NUL/alias
recovery. Normal Git ancestry is retained; engineering checks do not imply
organizer acceptance.
[Candidate and release status](acceptance.md#serialization-work-and-join-allocation-bounds-0135).

## Earlier release (0.1.34)

Mooncakes **0.1.34** is published from `09385ea`, which passed complete local
and [Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47622980184)
verification. It reduces long-number normalization allocations by copying
contiguous significant digits. Nine paired rounds show lower time/RSS for
three measured long-significand inputs; controls and scope are documented.

Each mode passed 129 units, 892 official cases, 28,110 work-budget probes,
458 budget neighbors and 640 independent numeric checks with 18 neighbors.
All 40 budget-tool, three numeric-tool and seven registry-tool Node.js tests
and all 51 standard release benchmark workloads passed. CI passed all 24
Python audit tests; local Windows passed 23 with one OS-permission skip.

Formal publication returned 200 OK. The audited 124-file ZIP passed complete
independent extraction checks. A fresh exact-version registry consumer
verified every installed byte and passed both public-API fixture modes.
Normal Git ancestry is retained; technical checks do not imply organizer
acceptance.
[Candidate and release status](acceptance.md#long-number-normalization-allocation-reduction-0134).

## Earlier release (0.1.33)

Mooncakes **0.1.33** is published from `4ace3cd`, which passed complete local
and [Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47619833133)
verification. It repairs long-number exponent cancellation in to_number,
bounded JSON input and numeric representation validation.

Each mode passed 126 units, 892 official cases, 28,110 budget probes and
458 batch neighbors. All 40 budget-tool and seven registry-tool Node.js tests
and all 49 standard release benchmark workloads passed. CI passed all 24
Python audit tests; local Windows passed 23 with one OS-permission skip.

Formal publication returned 200 OK. The 119-file archive passed independent
extraction checks, including both complete budget modes. A fresh registry
consumer installed exact version 0.1.33; every installed file matches the
upload and both public-API fixture modes passed. GitHub retains normal
commit ancestry. No performance gain or organizer acceptance is implied.
[Repair and release status](acceptance.md#long-number-conversion-repair-0133).

## Earlier release (0.1.32)

Mooncakes **0.1.32** is published from `3eb6095`, which passed complete local
and [Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47615608533)
verification. Each mode passed 116 units, 892 official cases, 18,741 budget
probes and 362 batch neighbors. The 32 budget-tool and seven registry-tool
Node.js tests and all 45 standard release benchmark workloads passed.
CI passed all 24 Python audit tests; local Windows passed 23 and skipped one
OS-permission-dependent link test.

The independent model checks ordinary function arguments, runtime arity,
null selection and Unicode scalar lengths, with explicit model-side coverage.
Three public-API regressions and the registry fixture cover error priority
and recovery. Evaluator semantics and production CLI options are unchanged.

Preflight returned 202 Accepted and formal publication returned 200 OK.
Independent extraction passed both modes and tooling checks.
A fresh exact-version registry consumer passed both API modes, including
function cases; all 116 installed files match the upload byte for byte.
[Release evidence](acceptance.md#ordinary-function-work-budget-verification-0132)
and [release commands](publishing.md) describe the verified stages.

## Earlier release (0.1.31)

Mooncakes **0.1.31** is published from `0998dd1`, which passed complete local
and [Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47612354913)
verification. Each mode passed 113 units, 892 official cases, 9,366 budget
probes and 268 batch neighbors. All 31 Node.js tooling tests and 45 standard
release benchmark workloads passed. CI passed all 24 Python audit tests;
local Windows passed 23 and skipped one OS-permission-dependent link test.

Reusable archive/registry-consumer commands now bind each attempt to source,
archive and fixture identities. They detect missing downloads, changed files,
unsafe ZIPs and ambiguous success markers. Default CI runs their offline
regressions and the API fixture against source. It pins Python 3.13.17 to
support Ubuntu 26.04 and Windows. Evaluator semantics are unchanged.

Preflight returned 202 Accepted and publication returned 200 OK.
Independent extraction passed both modes and tooling checks. The new real
registry-consumer entry point passed both API modes; all 115 installed files
match the upload byte for byte.
[Release evidence](acceptance.md#reproducible-release-verification-0131) and
[release commands](publishing.md) describe the verified stages.

## Earlier release (0.1.30)

Mooncakes **0.1.30** is published from `e75a1cf`, which passed complete local
and [Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47608913882)
verification. Each mode passed 113 units, 892 official cases, 9,366 independent
budget probes and 268 batch neighbors. All 24 Node.js tooling tests and
45 standard release benchmark workloads passed.

The model now checks logical short circuits, JSON operand values, negation
and pipe contexts. Replay rejects unchecked extra fields and malformed UTF-16,
normalizes negative zero, and splits deep results before independent output
limits interfere with work-budget checks. Evaluator semantics are unchanged.

Preflight returned 202 Accepted and formal publication returned 200 OK.
Independent extraction passed both modes, including a 200-case deep-result
replay. A new exact-version registry consumer passed the historical public
API fixture and new logical-budget tests in both modes; all 107 installed
files match the ZIP byte for byte.
[Release evidence](acceptance.md#short-circuit-work-budget-verification-0130)
and [budget-check commands](work-budget-checks.md) describe the scope.

## Earlier release (0.1.29)

Mooncakes **0.1.29** is published from `32185b4`, which passed complete local
and [Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47605691866)
verification. Each mode passed 111 units, 892 official cases and the new
3,129 work-budget probes with 206 batch neighbors. Ten Node.js tooling tests
and all 45 standard release benchmarks passed.

The fixed-seed independent model adds precise budget boundaries, bounded
failure replay and corpus fingerprints. Test-only host code stays outside
the reusable library; evaluator semantics are unchanged.

Preflight returned 202 Accepted and formal publication returned 200 OK.
Independent extraction passed both modes including the new budget suite.
A fresh registry consumer passed public API checks in both modes; all 106
installed files match the upload byte for byte.
[Release evidence](acceptance.md#model-based-work-budgets-0129) and
[budget-check commands](work-budget-checks.md) describe the scope.

## Earlier verification (2026-12-06)

Empty-object equality and early-key benchmarks now accompany exact-budget,
ancestor-sibling and mutation/recovery regressions. Source `b5ddfa4` passed
complete local and [Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47603345571)
verification: 111 units and 892 official cases per mode. The release benchmark
passed 45 workloads and the three new cases also passed debug.

Both runtime candidates were withdrawn after comparing gains in empty-object
cases with other workloads. The final benchmark matches the experimental
baseline byte for byte. Runtime code and published Mooncakes version remain
**0.1.28**; this round retains tests, benchmarks and documentation.
[Verification evidence](acceptance.md#empty-object-traversal-verification-2026-12-06)
and [experiment results](performance.md#empty-object-traversal-experiments-2026-12-06).

## Earlier release (0.1.28)

Mooncakes **0.1.28** is published from `049ecc8`, which passed complete local
and [Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47549235482)
verification. Each mode passed 108 units and 892 official cases.
The standard release benchmark passed 42 workloads and all five new object
workloads passed debug. A single object member is compared directly while
preserving left-key charges, missing-key results and ancestor traversal.

Preflight returned 202 Accepted and formal publication returned 200 OK.
Independent extraction and a fresh registry consumer passed both modes;
all 97 installed files match the upload byte for byte.
[Release evidence](acceptance.md#single-member-object-comparisons-0128) and
[initial/repeated measurements](performance.md#single-member-object-comparisons-in-0128)
record the source and observed performance tradeoffs.

## Earlier release (0.1.27)

Mooncakes **0.1.27** is published from `8193b67`, which passed complete local
and [Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47546641223)
verification. Both modes passed 104 units and 892 official cases.
The standard release benchmark passed 37 workloads and all three new deep
workloads passed debug. Singleton arrays compare their only children
directly, preserving budget charges, siblings and input-depth rejection.

Preflight returned 202 Accepted and formal publication returned 200 OK.
Independent extraction and a fresh exact-version registry installation
passed both modes; all 96 installed files match the upload byte for byte.
[Release evidence](acceptance.md#singleton-array-comparisons-0127) and
[paired measurements](performance.md#singleton-array-comparisons-in-0127)
include the exact source and observed tradeoffs.

## Earlier release (0.1.26)

Mooncakes **0.1.26** is published from `c6ecf17`, which passed full local and
[Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47544235418)
verification. Both modes passed 101 units and 892 official cases.
The standard release benchmark passed 34 workloads and the seven new cases
also passed debug. Array membership reuses comparison scratch within one
call while preserving budget accounting, short-circuit and error order.

Preflight returned 202 Accepted and formal publication returned 200 OK.
Independent package checks and a fresh registry consumer passed in both
modes; all 95 installed files match the upload byte for byte.
[Release evidence](acceptance.md#array-membership-scratch-0126) and
[paired performance measurements](performance.md#array-membership-in-0126)
include the exact source and observed tradeoffs.

## Earlier release (0.1.25)

Mooncakes **0.1.25** is published from `684d391`. Preflight returned
202 Accepted and formal publication returned 200 OK. The independently
extracted archive passed both modes, including 98 unit tests and 892
official cases per mode. A fresh exact-version registry installation
matched all 94 archive files and passed public API regression checks in
debug and release. The published change improves structural equality
traversal while preserving work budgets and short-circuit behavior.
[Release evidence](acceptance.md#registry-release-2026-12-06)

## Earlier status (2026-12-05)

Equality comparison now reuses cursors for open containers, with unchanged
work-budget accounting and short-circuit order. Complete local and
[Windows/Ubuntu CI](https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/47537704846)
verification passed for `25b6fdf`: 98 units, 892 official cases,
20,625 equality-property queries and 8,207 composition queries per mode.
The release benchmark passed 27 workloads; five new cases also passed debug.
Paired timings and memory tradeoffs are recorded in the
[performance report](performance.md#structural-equality-in-0125).

This verification round initially synchronized GitHub only. Publication and
registry-consumer verification subsequently completed on 2026-12-06.
[Verification evidence](acceptance.md#structural-equality-cursors-2026-12-05)

### Map and nested projection benchmarks

Five additional workloads cover flat/nested map, nested projection and
early failures. The standard performance command passed 22 cases.
Reference-error ordering now has a public-API regression at low result
budgets. Local full verification and both CI platforms passed for
`5185e8c`, with 95 units and 892 official cases per build mode.
The measured capacity candidate was discarded after reviewing memory and
failure-path costs. Published library remains 0.1.24.
[Verification evidence](acceptance.md#map-and-nested-projection-benchmarks-2026-12-05)

### Materialized result limits

Result-element budget regressions cover intermediate collections, duplicate
keys, shared literals, zero-budget queries and recovery after exhaustion.
Both build modes passed 94 unit tests and 892 official cases locally and
in Windows/Ubuntu CI for `1487892`. The resource contract now explains
these counting rules. Published library remains 0.1.24.
[Verification evidence](acceptance.md#materialized-result-budgets-2026-12-05)

### Cumulative batch output limits

Public-API regressions now check exact cumulative batch size and node
limits, shared results, rejection recovery and bounded errors in a
10,000-item batch. Both modes passed 91 unit tests and 892 official cases
locally and in Windows/Ubuntu CI for `7047d95`.
Published library remains 0.1.24.
[Verification evidence](acceptance.md#cumulative-batch-output-budgets-2026-12-05)

## Earlier status (2026-12-04)

Long quoted field names are checked at expression length and batch compile
reuse boundaries. Compact and pretty round trips each cover 540 cases,
plus 15 boundary and recovery requests. Local checks and both platform
CI jobs passed for `8fe6517`. Published version remains 0.1.24.
[Verification evidence](acceptance.md#long-quoted-field-names-2026-12-04)

## Earlier status (2026-11-24)

Wide-object validation and serialization now have reproducible workloads in
the standard benchmark command. Added tests check shared-object accounting
and recovery after a cyclic mutation. Full local verification and both
platform CI jobs passed on `b998524`. Published library remains 0.1.24.
[Verification evidence](acceptance.md#wide-object-verification-2026-11-24)

## Earlier status (2026-11-21)

Mooncakes 0.1.24 is published from `a0e505f`.
JSON value validation reuses a cursor per open container. Local and
Windows/Ubuntu CI verification passed, and an independently downloaded
package passed fresh-consumer checks in both modes.
[Release evidence](acceptance.md#json-value-traversal-0124)

## Earlier status (2026-11-17)

Mooncakes 0.1.23 is available from release commit `947c893`.
It reduces the cost of validating preserved numeric text and adds a
serialization benchmark. The archive and a fresh installation passed
debug and release checks.
[Release evidence](acceptance.md#numeric-representation-validation-0123)

### Earlier 0.1.22 release

Mooncakes 0.1.22 is available from release commit `bb5a6b2`.
It speeds up JSON string and key size checks while preserving the
conservative output limits. The archive and a fresh installation passed
verification in debug and release.
[Release evidence](acceptance.md#json-string-budget-accounting-0122)

### Earlier 0.1.21 release

Mooncakes 0.1.21 is published from `e366747`.
It includes accurate JSON literal error offsets, wide array indexes and
slices, finite averages after running-sum overflow, fewer allocations for
expression-reference ordering, and PowerShell I/O fixes. Expression length
checks skip a scan when UTF-16 length proves the query fits.

Both Windows and Ubuntu CI passed for the release commit. A fresh consumer
installed the exact version and passed in debug and release.
[Release evidence](acceptance.md#expression-handling-and-cli-reliability-0121)

## Earlier status (2026-11-12)

### Delivery recheck

The clean checkout and both CI jobs passed for `fb6cc50`. The 0.1.20
registry archive matched its release checksum and all 81 files matched
the release source. A fresh consumer passed both JS build modes.
[Delivery evidence](acceptance.md#delivery-recheck-0120)

### Quick start and checked demos

The English and Chinese READMEs lead with installation, a minimal library
program, a CLI query, and the three scenario examples. Release history lives
in the changelog and acceptance log. Run `node examples/demo.mjs` to reproduce
the quick start and scenario outputs and see both batch error boundaries.
Full verification runs the same assertions in debug and release.

### Function error locations (0.1.20)

Type, arity and unknown-function diagnostics point to the function name.
Applicable resource errors can use an enclosing call. Offsets count Unicode
scalars from zero, and nested functions preserve the inner diagnostic.
Source `9dcf700` passed Windows and Ubuntu CI. Mooncakes 0.1.20 passed fresh
consumer checks in both modes. [Release evidence](acceptance.md#function-error-locations-0120)

### Bounded batch reuse (0.1.19)

Batch search can reuse one short compiled expression. Work budgets and
literal copies are fresh for each request. Paired release benchmarks showed
lower median latency for repeated requests. Windows and Ubuntu CI passed for
`9ee0f09`. The published 0.1.19 passed fresh consumer checks in both modes.
[Performance evidence](performance.md#batch-reuse-in-0119) · [Release evidence](acceptance.md#bounded-batch-reuse-0119)

### Compiled JSON literal ownership (0.1.18)

Each search lazily copies evaluated array and object literals by source
position. Nested mutations of a returned literal stay within that invocation.
Input-derived results can share caller collections. The first copy of each
literal charges its JSON nodes to the step budget. Tests cover mutation,
repeated literal visits, input revalidation, retry after failure and the
depth boundary. See [library ownership](usage.md#reproducible-library-example).
Source commit `3c3bcf4` passed Windows and Ubuntu CI. Mooncakes 0.1.18 passed
fresh consumer checks in both modes. [Release evidence](acceptance.md#compiled-json-literal-ownership-0118)

### Unified verification

Run `node scripts/verify.mjs` for the same full check used by Windows and
Ubuntu CI. The JSON report records the source SHA and working tree state,
toolchain, build mode, timings, status and available counts for each check.
The official suites reuse the existing CLI artifacts. Windows includes the
PowerShell smoke test. See the [local verification results](acceptance.md#unified-verification-2026-11-12).

### MoonBit toolchain compatibility

GitHub main targets the JS backend with MoonBit `0.10.20+65efd5b93`.
Current declaration syntax and regenerated interfaces restore the formatter
and strict checks on this version. Windows and Ubuntu CI read the compiler pin
from `toolchain.json` and record the installed version in their artifacts.
See [acceptance evidence](acceptance.md#moonbit-toolchain-compatibility-2026-11-12)
for the local test results and the CI history.

### Bounded failure reduction (test tooling only)

`scripts/minimize-failure.mjs` now reduces saved property-test failures with
bounded attempts/time, two observations per accepted candidate and distinct
semantic/process failure signatures. Supported JSON inputs get independently
recomputed expectations; opaque fixtures and expression text stay intact.
Ordered batch dependencies are preserved. Outputs replay through existing
property harnesses; exit 0 means a confirmed reproducer, not a passing library.
Both modes passed 12 reducer tests, full verification, 70 library units and 892
official cases, plus PowerShell smoke. Composition corpus extraction preserved
its fingerprint and coverage. The retained minimized bool/number fixture tests
a deliberately injected defect; no new runtime defect or release is claimed.
Source 3212648 passed Windows/Ubuntu CI 43012204548 from clean checkouts.
The following documentation-only commit records that source evidence.
Published runtime remains 0.1.17.

### Reproducible composition checks (test tooling only)

`scripts/composition-properties.mjs` adds a controlled seeded grammar with
independent expected-value closures: 8,192 generated queries and 15 explicit
normative cases per mode. Full verification compares corpus hashes and category
counts across debug/release; failures are captured for standalone replay and CI
artifacts. Known Python-reference deviations have explicit specification-based
expectations, not blanket exemptions. No Python or local audit cache is needed.
Both modes passed locally, along with full verification, release units, official
compliance and PowerShell. Failure-path probes passed as recorded in acceptance.md.
Source 88b6e0b passed Windows/Ubuntu CI 43001037541 from clean checkouts.
The following documentation-only commit records that result. Runtime/package stay 0.1.17;
no new publication or new runtime defect is claimed.

### Reproducible equality checks (test tooling only)

The equality audit is now `scripts/equality-properties.mjs`, integrated into both
verification modes with actual counts, failure capture and replay. Each mode
passed 4,125 pairs / 20,625 queries. Deliberate wrong-output and missing-process
probes verified failure receipts and replay from outside the repository.
Full local checks, release units, both official suites and PowerShell passed.
Source 8e05104 passed Windows/Ubuntu CI 42963695185 from clean checkouts.
The following documentation-only commit records that source evidence. Runtime/package remain 0.1.17;
no new publication. See CONTRIBUTING.md for standalone and replay commands.

### Function/composition follow-up (documentation only)

Rechecked original main at 7ac06e1 and reran full local verification, release
units, debug/release official cases and PowerShell successfully. New seeded
function compositions tested 60,384 pairs per mode. All 15 differences per mode
were reference implementation deviations (seven nonnumeric ordering, three merge
argument-type and five bool/number contains cases); no new MoonJMES runtime bug
was established. See acceptance.md for scope, script hash and actual receipts.
Corrected stale README version/counts. Runtime and verified registry version
remain 0.1.17; no republish or fresh consumer install was performed this round.
The following release evidence is historical, not newly executed publication.


### 0.1.17 projection scope and unary precedence

Fixed suffixes incorrectly continuing through parenthesized projections and
unary negation incorrectly swallowing low-binding suffixes. No evaluator/API
change. Both modes passed 13,560 differential composition cases, 70 unit tests,
892 official cases, 288 new CLI regression cases, 80 boundary checks and 256
mutations. Full verification and PowerShell passed. Source ca9f7fd is synchronized
to original main. CI 42175190843 passed on Windows and Ubuntu; the 66-entry archive
passed clean-extraction verification. Mooncakes returned 200 OK for 0.1.17.
A fresh consumer downloaded exact 0.1.17 and passed new and retained checks in
both modes. Current verified registry version is 0.1.17. The following docs-only
commit records receipts; see acceptance.md for the source SHA, CI link and hash.

### Earlier release: 0.1.16 atomic flatten operator

Fixed separated empty brackets being accepted as flatten, including skipped
branches and empty filters. Lexer/public API tests plus 45 isolated-process
regressions now enforce contiguous `[]`. Both modes passed 67 unit tests,
892 official cases, 80 boundary checks and 256 mutations, plus JSON roundtrips,
API examples, scenarios and PowerShell. Source commit 63f5a2e is on original main,
and CI 42173155305 passed on Windows and Ubuntu. The 66-entry archive passed
clean-extraction verification. Mooncakes returned 200 OK for 0.1.16, and a fresh
consumer downloaded it and passed new and retained regressions in both modes.
Current verified registry release is 0.1.16. The following docs-only commit records
the receipts; see acceptance.md for the source SHA, CI link and archive hash.

### Earlier release: 0.1.15 reference placement

The parser rejects misplaced references before evaluation, including skipped branches and empty filters. Source 8f9e01b passed Windows and Ubuntu CI. Mooncakes 0.1.15 was published and verified from a fresh consumer in debug and release. See acceptance.md for release evidence.

### Earlier audit: verification target isolation (2026-11-03)

- CLI/I/O probe: 11 invalid and three valid forms passed in debug/release.
- Fixed inherited JMES_CLI_PATH redirecting debug harnesses away from the built
  artifact. Full verification pins both build paths and records them in receipts.
- Full local verification passed with the unusable path retained: 63 units,
  35 boundary/256 mutation checks per mode and JSON roundtrips. Official 892/892
  per mode and PowerShell passed. Source 21e44d5 is on original main;
  Windows/Ubuntu CI 41655347262 passed with the injected-path regression.
  Following docs-only commit records the receipt.
- Runtime and published version stay 0.1.14; no new package publication.

### Previous audit: verification tooling (no new library release)

- Object keys/escaping: 531 cases plus duplicate JSON keys pass in both build
  modes and both output formats; retained as scripts/json-roundtrip.mjs.
- Fixed stale hardcoded report count (33 instead of actual 35), deriving counts
  from the harness. Failed new runs cannot leave an earlier success receipt.
- Full local verification and deliberate failure probe passed. Source 054deec
  is on original main; Windows/Ubuntu CI 41305826247 passed, including both
  conformance modes. Following docs-only commit records the receipt.
- Runtime/API/version unchanged. Published library stays 0.1.14; no republish.

### Previous release: 0.1.14

- Reject forged numeric repr in caller-constructed Json before evaluation or
  bounded serialization; preserve matching precision text and batch isolation.
- Reproduced the missing validation in both build modes. This is a direct library
  boundary issue, not a demonstrated CLI JSON injection.
- Local: 63 unit tests in both modes, 892 official cases per mode, 35 adverse/256
  mutations per mode, CLI, examples and PowerShell passed.
- Source fb53008 is on original main; Windows/Ubuntu CI 41305257961 passed.
  The 65-file archive passed inspection and fresh-extraction verification.
- Mooncakes returned 200 OK for 0.1.14. A new consumer downloaded the exact version
  and passed numeric representation, precision-text and batch checks plus retained
  regressions in both modes. See acceptance.md for hash and receipts.
- Current verified release: 0.1.14. Following docs-only commit records evidence;
  older entries are historical.

### Previous release: 0.1.13

- Fix inconsistent filter-opener syntax validation across root/postfix/nested
  contexts. Preserve literal content, valid whitespace and Unicode offsets.
- 30 invalid function calls showed no defect; retained them as CLI regressions
  alongside malformed filter batch isolation. Local: 60 units, 892 official cases
  per mode, 35 adverse/256 mutations per mode, examples and PowerShell passed.
- Source 7443279 is on original main; Windows/Ubuntu CI 41280805125 passed.
  The 65-file archive passed inspection and fresh-extraction verification.
- Mooncakes returned 200 OK for 0.1.13. A new consumer installed that exact
  release and passed filter syntax/literal behavior and retained regressions
  in both modes. See acceptance.md for receipts and archive hash.
- Current verified release: 0.1.13. Following docs-only commit records evidence;
  older entries are historical.

### Previous release: 0.1.12

- Fix compound expression reference precedence; valid map/ordering references
  with boolean, comparison and pipe operators now retain the whole expression.
- Added nested/delimiter/lazy-branch and budget/reuse regressions. Targeted local
  slice audit: 2,100 cases match Python slicing in each mode, no defect found.
- Local: 58 unit tests, 892 official cases per mode, 35 adverse/256 mutations
  per mode, examples and PowerShell passed.
- Source 1852abd is on original main. Windows/Ubuntu CI 41279980902 passed.
  The 65-file release archive passed inspection and fresh-extraction verification.
- Mooncakes returned 200 OK for 0.1.12. A new consumer downloaded that exact
  version and passed compound references and retained regressions in both modes.
- Current verified release is 0.1.12; see acceptance.md for receipts and hash.
  Following docs-only commit records evidence; older entries are historical.

### Previous release: 0.1.11

- Reproduced and fixed the 8-million-character string reversal heap abort.
- Meter string length without a character array; precharge reverse before output
  allocation and iterate Unicode backward without temporary character arrays.
- Local: 54 units, 892 official cases per mode, 35 adverse/256 mutation checks
  per mode, examples and PowerShell passed.
- Source 7a4a92c is on original main. Windows/Ubuntu CI 41279214295 passed.
  The 65-file archive passed inspection and fresh-extraction verification.
- Mooncakes returned 200 OK for 0.1.11. A fresh consumer downloaded the exact
  version and passed large-string guards, Unicode and retained regressions in
  debug/release. See acceptance.md for hash and receipts.
- Current verified version is 0.1.11. The following docs-only commit records
  receipts; older entries are historical. No final organizer acceptance claimed.

### Previous release: 0.1.10

- Meter all ordering scans/comparisons, including Unicode prefixes. Stable
  bottom-up merge sort propagates budget errors; input arrays stay unchanged.
- Local: 52 unit tests, 892 official cases per mode, 33 adverse/256 mutation
  checks per mode, examples and PowerShell. Independent sorting checks cover
  merge boundaries and ties. Larger sorts may now need a higher trusted budget.
- Source `e959381` is on main; Windows/Ubuntu CI 41161293727 passed. The 65-file
  archive passed inspection and fresh-extraction verification. Mooncakes returned
  200 OK; a new consumer installed exact 0.1.10 and passed all six ordering
  budget guards, ordinary sorting and retained regressions in both modes.
- Use 0.1.10 for current submissions. Acceptance.md records hash and links;
  following docs-only commit records receipts. Older entries are historical.

### Previous release: 0.1.9

- Reject non-finite intermediate scalar results before parent expressions can
  hide them. Lazy branches remain lazy and compiled queries recover on next call.
- Local checks: 49 units, 892 official cases per mode, 27 adverse/256 mutation
  checks per mode, examples and PowerShell passed. Numeric precision and avg
  running-sum overflow behavior are explicitly unchanged.
- Source `c12303a` is on main; Windows/Ubuntu CI 41038798979 passed. The 64-file
  archive passed inspection and fresh-extraction verification. Formal Mooncakes
  publication returned 200 OK; a new consumer installed exact 0.1.9 and passed
  overflow/lazy-branch plus retained regression checks in both modes.
- Use 0.1.9 for current submissions. See acceptance.md for hash and links. The
  following docs-only commit records receipts; previous records are historical.

### Previous release: 0.1.8

- Corrected UTF-16 ordering to JMESPath Unicode code-point order across all six
  sort/extreme functions. Iterator comparison avoids per-comparison char arrays.
- Local validation: 46 unit tests, 892 official cases per mode, all previous
  25/256 adverse tests per mode, examples and PowerShell passed. New vectors
  cover supplementary planes, prefixes, ties, normalization boundaries and numbers.
- Source `24b1231` is on main. Windows/Ubuntu CI 41036477186 passed; the 64-file
  archive passed inspection and fresh-extraction full verification. Mooncakes
  publication returned 200 OK. A new consumer installed exact 0.1.8 and passed
  all six ordering functions and retained safety regressions in both modes.
- Use 0.1.8 for current submissions. Acceptance.md records the archive hash and
  links; following docs-only commit records receipts. Earlier sections are historical.

### Previous release: 0.1.7

- CLI stream errors now exit 2 without unhandled exceptions. Diagnostic control
  characters are escaped to prevent multiline/terminal manipulation.
- Added five real-process CLI cases in both modes (read-only stdout, read-only
  stderr, both unavailable, closed pipe, hostile option). All local checks pass:
  43 unit tests, official 892/892 per mode, existing 25/256 adverse tests per mode,
  examples and PowerShell smoke. Details and limitations are in usage.md.
- Source `fe9cbc7` is on main; Windows/Ubuntu CI 41034982842 passed. The 64-file
  archive passed fresh-extraction verification. Mooncakes returned 200 OK for
  0.1.7; a new consumer passed API regressions and the downloaded CLI integration
  suite in both modes. Hash and links are in acceptance.md.
- Following docs-only commit records verified receipts. Earlier release notes
  below are historical. Use 0.1.7 for current submissions, retaining Git history.

### Previous release: 0.1.6

- Added constant-space JSON text preflight and public parse_json_bounded.
  Text search, CLI batch and expression JSON decoding share the guards.
- The known 12 MB escaped-string decoder crash is now a whole-transport error;
  excessive lexical tokens also fail before allocation. Existing 4.8 MB
  conversion batch isolation remains passing. No universal heap guarantee.
- Local checks: 43 unit tests, 25 adversarial/256 mutations per mode, 892 official
  cases per mode, API example, three scenarios and PowerShell smoke passed.
- Source `95be832` is on main; Windows/Ubuntu CI 40836861937 passed. Inspected
  64-file archive passed full verification after extraction. Formal Mooncakes
  publication returned 200 OK; a fresh consumer installed exact 0.1.6 and
  passed new API/guard and all retained regressions in both modes.
- See acceptance.md for archive hash and links. The following docs-only commit
  records observed receipts. Earlier version notes below are historical; their
  reported decoder case is addressed by 0.1.6, not a universal heap guarantee.

### 0.1.5 released

- Fixed allocation of arbitrary encoded JSON inside to_number; scalar scanning
  is now metered. Exact number grammar and whitespace compatibility retained.
- Local: 39 unit tests; 22 adversarial checks/256 mutations per mode; 892 official
  cases per mode; examples and PowerShell passed. The 4.8 MB conversion regression
  now preserves both neighboring batch results under the 192 MiB test heap.
- Separate remaining limitation: core transport decoding can exhaust constrained
  host memory before in-memory checks (12 MB escaped-string probe). Do not claim
  universal heap safety; resource-limits.md describes deployment boundaries.
- Source `a763059` is on existing main; CI 40834983084 passed both OS jobs.
  61-file extracted archive passed full verification. Mooncakes returned 200 OK
  for 0.1.5, and a fresh consumer passed conversion and historical regressions
  in both modes. See acceptance.md for the SHA-256 and links.
- At that checkpoint the submission version was 0.1.5. Following sections describe earlier
  releases; do not repeat publication of an existing version.

### Additional audit: 0.1.4 released

- Corrected null multi-select and null-left subexpression function semantics;
  preserved previous resource guards. Added three unit tests and both-mode CLI regressions.
- Added complete library example, batch file, API/error guide and contributor
  guide. Fixed quick-start paths and PowerShell invocation from another directory.
- Aligned the agent setup with the CI toolchain instead of downloading latest.
- Local checks passed: 37 unit tests, library example in both modes, three
  scenarios, CLI plus 20 adversarial/256 mutation checks per mode, 892 official
  cases in each mode, and PowerShell out-of-directory smoke.
- Source commit `bedcd49470e1e7c1e7c5ea80629c861beca7d6e2` is on main with
  original history intact. Windows/Ubuntu CI 40833672916 and pinned development
  setup 40833672917 passed. Both evidence artifacts were uploaded.
- On 2026-10-29 Mooncakes formal publication returned 200 OK for 0.1.4. The
  61-file archive passed a fresh-extraction verification; a new consumer installed
  exact 0.1.4 and passed null semantics and prior safety regressions in both modes.
  Archive hash and links are in acceptance.md. This evidence update is docs-only.
- No known failing checked case remains. This finite audit does not establish
  absolute correctness or organizer acceptance. That checkpoint used 0.1.4.

### Previous verified release: 0.1.3

- Project: MoonJMES, module `JingLan0v0/jmespath`.
- Repository: https://github.com/JingLan0v0/moonbit-jmespath . Continue on the existing main, preserving ordinary Git history for rollback.
- The participant supplied the organizer's October initial-review approval notice for this repository. Final acceptance/payment are still pending.
- Source version: 0.1.3. It preserves September's parser fix and additionally prevents the separately reproduced 255-level function evaluator crash, bounds expanded JSON and batch output, and uses iterative, work-budgeted equality.
- Local validation: 34/34 unit tests with warnings denied; three scenarios; debug/release CLI checks, each with 20 adversarial cases and 256 deterministic grammar mutations; official compliance 892/892 in each mode; PowerShell smoke.
- Source commit `7d84925484559cedd81121da75161dfe3e64f2c7` is on public main. Windows and Ubuntu CI passed: https://github.com/JingLan0v0/moonbit-jmespath/actions/runs/40682667445 . Both per-OS evidence artifacts were uploaded.
- Version 0.1.3 was published with registry 200 OK, after archive inspection and fresh-extraction verification. A new consumer installed the exact release and passed normal queries, three adverse batch items with valid neighbors, and bounded serialization in debug and release. Details and archive hash are in acceptance.md.
- Git transport timed out, so the existing authenticated GitHub API connection path uploaded the identical Git tree and commit, retaining its original parent. Local and remote source IDs match. The following evidence update changes documentation only.

## Durable entry points

- competition.md: current notice, requirements and organizer-only decisions.
- acceptance.md: separate local, CI and registry evidence; historical 0.1.2 evidence remains available.
- resource-limits.md: exact parser, execution, JSON and batch limits.
- publishing.md: preflight, archive review, publication and fresh install.
- architecture.md: pure MoonBit core versus Node CLI host boundaries.

## Continue after interruption

1. Check working tree and remote main without discarding user changes.
2. Do not repeat successful checks unless code/build inputs changed or a new concern warrants it. toolchain.json pins the compiler and Node version.
3. For code changes run `node scripts/verify.mjs`. It includes both compliance modes and the Windows PowerShell smoke check. Set MOON_BIN and MOON_HOME to the same installation if using a separate toolchain.
4. Push normal commits, verify the exact remote SHA and both CI jobs, and record their URLs. For a future release, follow publishing.md; all recorded releases are already published and must not be overwritten. A dry run is not publication, and a timeout requires checking the registry before retrying.
5. Install the exact published version in a new consumer project and exercise library batch isolation and bounded serialization. Update evidence only after observing the result. Do not guarantee organizer acceptance.
