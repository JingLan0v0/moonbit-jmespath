# Library, CLI and error contracts

The current release supports MoonBit's JS backend. Node.js supplies the CLI
host. The library itself has no file/network I/O. Use `toolchain.json` for the
verified compiler/runtime versions; a newer compiler is not automatically tested.

## Reproducible library example

In this checkout run `moon run examples/library --target js` (or
`.\scripts\moon.ps1 run examples/library --target js` in PowerShell).
The committed `examples/library/main.mbt` and `moon.pkg` form a complete program.
Its output is:

```text
["Ada"]
[]
error: invalid_type
```

In your own MoonBit module, first run `moon add JingLan0v0/jmespath`, then copy
the example's package imports and function. Use `--target js`. Keep the generated
dependency version in your module configuration for reproducibility.

`compile` validates syntax/limits once; `Compiled::search` checks each input and
starts fresh evaluation counters. `search` compiles and evaluates once.
`search_json` parses JSON text before searching. `stringify_bounded` validates
the expanded JSON before serializing it. None of these APIs mutate input JSON.
Each search reads the current input, validates it again, and starts fresh
evaluation state after a previous success or error.

Returned arrays and objects may share collections with the supplied input.
For example, `search("items", input)` can return the same array stored under
`items`, so changing it can affect later searches on that input. Batch results
can share input collections in the same way. Treat input and shared results as
read-only while evaluating. Make a separate copy when you need a result that
can be modified independently of the input.

Since 0.1.18, each search copies an evaluated array or object literal once.
Mutating a returned literal cannot affect later searches on the same
`Compiled` query. Results within one search can share that per-call copy.
Copying charges one work step per literal JSON node on its first evaluation,
so callers with very tight `max_steps` may need to raise that limit.

Since 0.1.6, `parse_json_bounded(text)` exposes the shared preflight/decoder.
Use `search_batch(parse_json_bounded(text))` for a text batch with the same
transport guards as the CLI. It caps total text, raw string-token size, lexical
token count and nesting before building JSON. It leaves per-item shape checks
to search_batch; transport errors necessarily reject the entire input. Source
escape sequences count toward string-token size. See resource-limits.md.

Catch `JmesPathError(d)` and branch on `d.code`, not the human-readable message.
`d.offset` is a zero-based Unicode scalar index into the expression. Since
0.1.20, function type, arity and unknown-function errors point to the function
name. A resource error raised during a call can use its enclosing function as
a location. Nested calls preserve an inner location when available. Input and
output guards and other errors without an expression location can still report
0, which is also the offset of a function at the start of an expression.
Batch error messages may be truncated. Codes remain stable.

For example, `'月😀' | length()` reports `invalid_arity` at offset 7.
The emoji counts as one Unicode scalar.

| Code | Meaning / caller action |
| --- | --- |
| `syntax` | Invalid expression; correct the expression |
| `invalid_json` | Invalid JSON text; correct the input |
| `invalid_type` | Function received an unsupported type |
| `invalid_arity` | Incorrect function argument count |
| `unknown_function` | Unsupported function name |
| `invalid_value` | Invalid limits/value, zero slice step or non-finite result |
| `invalid_batch` | Top level is not an array or an entry lacks valid fields |
| `limit_exceeded` | A documented resource budget was exhausted |

See [resource-limits.md](resource-limits.md) before accepting untrusted input.
Budgets provide bounded operations/input/output, not an OS isolation boundary.

## JSON conversion budgets

Non-string `to_string` calls now pay the compact JSON preflight estimate to
max_steps before serialization. Large conversions can therefore exhaust the
work budget even when their final text fits the output-size limit. Repeated
conversions pay separately; String arguments return their existing value.
[Exact fees and examples](resource-limits.md#json-conversion-work).

## CLI automation

Run `moon run cmd/main --target js -- --help` for options. `--compact` changes
formatting, not values. FILE defaults to stdin; `-` explicitly selects stdin.
The CLI's `--` ends its option parsing (after Moon's own `--` separator).

| Outcome | Exit | stdout | stderr |
| --- | --- | --- | --- |
| Single query succeeds, including a null result | 0 | JSON result | empty |
| Batch processed, including per-item errors | 0 | JSON response array | empty |
| Query error / unreadable file / malformed batch transport | 2 | empty | diagnostic |
| Output stream fails / downstream closes its pipe | 2 | possibly partial | best-effort I/O diagnostic |

Since 0.1.7 stdout/stderr errors are handled rather than emitted as unhandled
Node exceptions. If stderr is also unavailable, only exit status 2 remains.
Previously written output cannot be retracted; check the exit status before
using a redirected file, and use a temporary file plus rename when atomic
application-level updates are required. A downstream consumer intentionally
closing early also produces exit 2 (including EPIPE).

CLI diagnostics are one line: embedded controls, Unicode line separators and
bidi formatting characters are printed as visible `\uXXXX` escapes. The final
newline remains. This affects stderr diagnostics only, not JSON results or
library Diagnostic values. Node's stream error behavior is documented in the
[official stream reference](https://nodejs.org/docs/latest-v24.x/api/stream.html#event-error).

Always inspect each batch `ok` field. A valid null result is `{ok:true,result:null}`,
not an error. Batch results preserve input order. JSON syntax or excessive
nesting of the transport itself cannot be isolated to individual requests.

Try `moon run cmd/main --target js -- --batch examples/batch.json`. It returns
three entries: `Ada`, an `invalid_arity` error, and `fallback`; exit status is 0.

Since 0.1.19, a batch can reuse its most recent successfully compiled short
expression when a later request has identical expression text. All requests
share the batch's `Limits`, and each search validates its own input and starts
with fresh evaluation counters and literal copies. The reuse slot is discarded
at the end of the batch.

## Compatibility edge cases

Since 0.1.21 the library accepts indexes and slice bounds beyond the
32-bit range. An out-of-range index returns `null`, slice endpoints clip to the
array, and an oversized step selects at most one item. The expression length
limit still applies. [JMESPath index and slice rules](https://jmespath.org/specification.html#index-expressions)

Since 0.1.9 non-finite intermediate scalar values are rejected before a parent
can consume them. `type(sum(@))` on `[1e308,1e308]` returns invalid_value rather
than a successful `"number"`. Similarly, wrapping an overflowing to_number
conversion cannot hide it. Unevaluated short-circuit branches remain skipped;
compiled queries can still be reused after errors. Since 0.1.21, `avg(@)` can
return a finite result for a finite numeric array even if
the running sum overflows. See resource-limits.md for rounding and work limits.

Since 0.1.8 string ordering follows Unicode code points, as required by the
[JMESPath sort specification](https://jmespath.org/specification.html#sort).
For example U+E000 sorts before U+10000, unlike UTF-16 code-unit ordering.
The same comparator serves sort/min/max and their _by variants. It performs
no locale collation or normalization: composed and decomposed spellings remain
distinct. Numeric ordering remains numeric, and input collections are not mutated.

Null multi-select input stays null; other false-like values (false, zero, an
empty string/array/object) still evaluate the selected expressions. Projections
omit null results; `map` retains them. Subexpressions evaluate the right side
using the left result, including null, so fallback functions can operate.

These regressions supplement the pinned official vectors. Behavior was checked
against the [JMESPath specification](https://jmespath.org/specification.html)
and the [official Python interpreter](https://github.com/jmespath/jmespath.py/blob/develop/jmespath/visitor.py);
no interpreter source is included. Passing a finite suite is not proof of
complete compatibility for every possible expression or input.
