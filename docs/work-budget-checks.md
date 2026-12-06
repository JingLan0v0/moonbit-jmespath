# Work-budget property verification

The complete `node scripts/verify.mjs` command builds a test-only executable
and runs this suite in debug and release. It also runs ten Node.js tests
for the model, failure handling and replay evidence. Production CLI options
are unchanged.

For a focused run, build the matching artifact first:

```sh
moon build test_support/work_budget --target js
node scripts/work-budget-properties.mjs
moon build test_support/work_budget --target js --release
node scripts/work-budget-properties.mjs --release
```

The deterministic seed is `0x20261206`. There are 1,024 generated scenarios
and 19 explicit reference cases. Each is probed below, at and above its required
budget: **3,129 boundary queries per mode**. Batch neighbors add 206 checks
that valid requests survive errors in the same batch.

Canonical JSON independently determines Boolean equality. A recursive visit
model determines work, without using the library's cursor implementation:

| Operation | Work |
| --- | --- |
| Each compared value pair | 1 |
| Two strings | Additional maximum of their UTF-16 lengths |
| Equal-length arrays | Children until the first mismatch |
| Same-size objects | Left keys in actual transmitted order; key UTF-16 length before right lookup; child work only for existing keys |
| `a == b`, `a != b`, `b == a` | 3 AST visits plus comparison work |
| Array `contains(a,b)` | 3 AST visits; each candidate adds 1 plus comparison work, stopping on a match |
| String contains or invalid subject/search types | 3 AST visits before result/type error |

The model uses the JSON serialization order actually sent to MoonBit,
including JavaScript's integer-index key ordering. Canonical key sorting is
used only for semantic equality. Special names such as `__proto__` use own
properties. Model values are finite JSON, bounded to 128 levels, 8,192 nodes
and 65,536 UTF-16 units per key/string. Shared references cannot survive JSON
transport; existing MoonBit mutation and shared-reference regressions remain.
The two operands share the model's 8,192-node bound. The harness receives
only expressions, data and budgets; expectations stay in the controller.

Full verification removes the prior executable, requires a nonempty rebuilt
artifact and records its SHA-256. It overrides inherited
`JMES_WORK_BUDGET_PATH` and compares debug/release coverage and corpus hashes.
Standalone runs require the matching prebuilt artifact.

Summaries and failure inputs are stored under `_build/`. A failure saves
the active cases; use its path to replay:

```sh
node scripts/work-budget-properties.mjs --replay _build/work-budget-debug-failure.json
```

Replay recomputes expectations. Its report uses a new directory under
`_build/replays/` so full-run evidence remains intact. `baseCorpusHash`
identifies the fixed generated corpus; `corpusHash` identifies the modeled
cases actually selected for that run. Raw replay files are limited to 8 MiB
and each harness request to 1 MiB/250 entries. Invalid protocol or results
fail verification rather than producing a passing report.
