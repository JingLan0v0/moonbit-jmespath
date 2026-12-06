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

The deterministic seed is `0x20261206`. There are 6,144 generated scenarios
and 103 explicit reference cases. Each checks one step below, at and above its
required budget: **18,741 boundary queries per mode**. The current corpus has
181 batches and 362 valid before/after neighbors. Every corpus scenario needs
at least two steps, so its lower probe is a valid positive budget.
A bare field/current node or a zero-argument function call can cost one step.
Such models can be probed at budget one, but budget zero is invalid configuration.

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
| Array `contains` | Evaluate arguments; each candidate adds 1 plus comparison work, stopping on a match |
| String `contains` or invalid types | Evaluate arguments before result/type checking |
| `&&`, `\|\|` | Evaluate left and right only when needed; preserve the selected JSON value |
| `!` | Evaluate its operand, then negate its JMESPath truth value |
| `\|` | Evaluate left, then right with the left result as current data |
| Ordinary functions | Visit the function node, then evaluate every argument left to right, stopping on the first error |
| `not_null` | Select the first non-null argument value after all arguments succeed; no additional work |
| `type` | Return the JSON type label after argument evaluation; no additional work |
| String `length` | One extra step per Unicode scalar, without normalization |
| Array/object `length` | Return the immediate member count; no per-child work |

The bounded grammar supports `a`, `b`, `@`, parentheses, `!`, `==`, `!=`, `&&`, `||`, `|`
and calls to `contains`, `not_null`, `type` and `length`.
An independent precedence-layer parser validates the whole expression,
including skipped branches. Expressions are bounded to 512 characters,
128 tokens, 96 AST nodes and 64 nested grammar entries. This remains a
verification subset, not a second complete query-language implementation.

Function arity is checked after arguments succeed. `contains` expects two;
`type` and `length` expect one; `not_null` expects at least one.
Validly parsed calls with a wrong count produce `invalid_arity` only if
execution reaches that check. An inner argument error can precede an outer
arity error. For example, `length(a,length(b))` with null `b` fails at the
inner type check after four AST visits, before the outer count is checked.
With a smaller budget, work exhaustion must be reported first.

Only null, false, empty string, empty array and empty object are false.
Numbers including zero are true. Logical operators return the selected
operand and keep the original input on their right side. Pipes change that
input, including to null. Ordinary functions evaluate their arguments before
dispatch; `not_null(a,length(b))` therefore evaluates the second argument
even when `a` is non-null. A string such as `月😀` has two scalar length
steps, while equality still charges three UTF-16 units.
See [function evaluation](https://jmespath.org/specification.html#function-expressions),
[the reference evaluator](https://github.com/jmespath/jmespath.py/blob/develop/jmespath/visitor.py)
and [length semantics](https://jmespath.org/specification.html#length).

Model-side coverage records both decisions of logical branches, pipes,
negations, null selection, function entry/length-type branches, argument
failures and arity failures. Final scenario outcomes are Boolean results,
other JSON results, invalid-type errors or invalid-arity errors.
These counters describe model traces, not instrumented production coverage.
Full verification requires every category and matching debug/release counts
and corpus hashes. Only executed argument visits and string scans count;
errors stop later arguments.

The root data object must contain exactly its own `a` and `b` fields.
Their finite JSON values share an 8,192-node bound, with depth at most 128
and at most 65,536 UTF-16 units per string/key. Strings and keys must contain
well-formed UTF-16, matching the harness's strict JSON decoding.
Extra root fields are rejected instead of being sent without modeling
their shape. Inputs are validated before the JSON wire round trip;
the round trip normalizes negative zero and fixes member order.
Canonical key sorting is used only for semantic equality; comparison work
uses transmitted key order and own-key lookups for special names.
Shared references cannot survive JSON transport; the MoonBit mutation
and shared-reference regressions remain.

The harness receives only expressions, data and budgets; expectations stay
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
Replay files are limited to 8 MiB; the runner splits by at most 200 modeled
requests plus neighbors, input bytes and a conservative 1 MiB response estimate.
A single request/result exceeding harness bounds is explicitly rejected.
Invalid inputs, protocol or results fail verification rather than producing
a passing report.
