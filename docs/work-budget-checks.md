# Work-budget property verification

The complete `node scripts/verify.mjs` command builds a test-only executable
and runs this suite in debug and release. It also tests the independent model,
failure handling and replay evidence. Production CLI options are unchanged.

For a focused run, build the matching artifact first:

```sh
moon build test_support/work_budget --target js
node scripts/work-budget-properties.mjs
moon build test_support/work_budget --target js --release
node scripts/work-budget-properties.mjs --release
```

The deterministic seed is `0x20261206`. There are 3,072 generated scenarios
and 50 explicit reference cases. Each checks one step below, at and above its
required budget: **9,366 boundary queries per mode**. The current corpus has
134 batches and 268 valid before/after neighbors. All generated scenarios
require at least two steps, so every lower probe is a valid positive budget.
A bare field/current-node model costs one step; zero is an invalid limit,
not a resource-exhaustion probe.

Canonical JSON independently determines equality. A recursive visit model
determines work, without using the library's cursor implementation:

| Operation | Work |
| --- | --- |
| Each visited AST node | 1 |
| Each compared value pair | 1 |
| Two compared strings | Additional maximum of their UTF-16 lengths |
| Equal-length arrays | Children until the first mismatch |
| Same-size objects | Left keys in transmitted order; key UTF-16 length before right lookup; child work only for existing keys |
| `==`, `!=` | Evaluate left, then right, then comparison work |
| Array `contains` | Evaluate both arguments; each candidate adds 1 plus comparison work, stopping on a match |
| String `contains` or invalid types | Evaluate both arguments before returning the result/type error |
| `&&`, `\|\|` | Evaluate left, and right only when needed; preserve the selected JSON value |
| `!` | Evaluate its operand and return its negated JMESPath truth value |
| `\|` | Evaluate left, then evaluate right using the left result as its current data |

The model supports a bounded grammar: `a`, `b`, `@`, parentheses,
`contains(left,right)`, `!`, `==`, `!=`, `&&`, `||` and `|`.
An independent precedence-layer parser validates the whole expression,
including skipped branches. Expressions are bounded to 512 characters,
128 tokens, 96 AST nodes and 64 nested grammar entries. It is a verification
subset, not another implementation of the complete query language.

Only null, false, empty string, empty array and empty object are false.
Numbers including zero are true. Logical operators return the selected
operand, which can be a container; they keep the original input for their
right side. Pipe expressions instead change that input, including to null.
See the [JMESPath specification](https://jmespath.org/specification.html#or-expressions).

Model-side coverage reports count both executed/skipped right sides of AND/OR,
pipes, negations, Boolean results, other JSON results and invalid-type errors.
These counters describe model traces, not instrumented production coverage.
Full verification requires every category and compares the counts and corpus
hash across debug/release. A type error is expected only after the modeled
work has been paid; a smaller budget must report work exhaustion first.

The root data object must contain exactly its own `a` and `b` fields.
Their finite JSON values share an 8,192-node bound, with depth at most 128
and at most 65,536 UTF-16 units per string/key. Strings and keys must contain
well-formed UTF-16, matching the test harness's strict JSON decoding.
Extra root fields are rejected instead of being sent without modeling
their shape. Inputs are validated before the JSON wire round trip;
the round trip normalizes negative zero to zero and fixes member order.
Canonical key sorting is used only for semantic equality; comparison work
uses transmitted key order and own-key lookups for special names.
Shared references cannot survive JSON transport; existing MoonBit mutation
and shared-reference regressions remain.

The harness receives only expressions, data and budgets. Expected values stay
in the controller. Full verification removes the prior executable, requires
a nonempty rebuilt artifact and records its SHA-256. It overrides inherited
`JMES_WORK_BUDGET_PATH`; standalone runs require the matching prebuilt artifact.

Summaries and failure inputs are stored under `_build/`. A failure saves
the active cases; use its path to replay:

```sh
node scripts/work-budget-properties.mjs --replay _build/work-budget-debug-failure.json
```

Replay recomputes expectations and compares complete JSON results. Its report
uses a new directory under `_build/replays/` so full-run evidence remains
intact. `baseCorpusHash` identifies the fixed generated corpus;
`corpusHash` identifies the modeled cases selected for that run.
Raw replay files are limited to 8 MiB and each harness request to
1 MiB/250 entries. The runner splits by at most 200 modeled requests plus
neighbors, input bytes and a conservative 1 MiB response estimate. This avoids
mistaking accumulated output limits for work exhaustion on deep JSON results.
A single request/result exceeding the harness bounds is explicitly rejected.
Invalid inputs, protocol or results fail verification rather than producing
a passing report.
