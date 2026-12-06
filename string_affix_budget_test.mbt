///|
fn assert_affix_work(
  source : String,
  a : Json,
  b : Json,
  required : Int32,
  expected : Json,
) -> Unit raise {
  let input = Json::object(Map([("a", a), ("b", b)]))
  for budget in [required - 1, required, required + 1] {
    let limits = {
      ..@jmespath.default_limits(),
      max_steps: budget,
      max_results: 0,
    }
    let query = @jmespath.compile(source, limits~)
    if budget < required {
      let error = try {
        query.search(input) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.message))
      }
      assert_eq(error, Some(("limit_exceeded", "evaluation exceeds max_steps")))
    } else {
      assert_eq(query.search(input), expected)
    }
  }
}

///|
test "affix predicates keep three AST visits across Unicode and long strings" {
  // These are code-point sequence predicates, without normalization or
  // grapheme grouping. Supplementary characters and NUL remain exact content.
  for
    (name, a, b, expected) in [
      ("starts_with", "月😀tail", "月😀", true),
      ("ends_with", "tail月😀", "月😀", true),
      ("starts_with", "é", "e\u0301", false),
      ("ends_with", "e\u0301", "\u0301", true),
      ("starts_with", "👩‍💻code", "👩‍", true),
      ("ends_with", "code👩‍💻", "💻", true),
      ("starts_with", "\u0000x", "\u0000", true),
      ("ends_with", "x", "\u0000", false),
      ("starts_with", "", "", true),
      ("ends_with", "", "x", false),
    ] {
    assert_affix_work(
      name + "(a,b)",
      Json::string(a),
      Json::string(b),
      3,
      Json::boolean(expected),
    )
  }
  let part = "月😀".repeat(21845) + "x"
  assert_eq(part.length(), 65536)
  // These bounded core comparisons retain AST-only logical work, even when
  // matching a 64Ki-unit string. This is not a CPU-instruction guarantee.
  for
    (source, subject) in [
      ("starts_with(a,b)", part + "tail"),
      ("ends_with(a,b)", "tail" + part),
    ] {
    assert_affix_work(
      source,
      Json::string(subject),
      Json::string(part),
      3,
      Json::boolean(true),
    )
  }
}

///|
test "affix eager argument errors retain locations while pipe and logic rebind" {
  for
    (source, text, required, code, offset) in [
      ("starts_with(a,b)", "{\"a\":0,\"b\":\"月😀\"}", 3, "invalid_type", 0),
      ("ends_with(a)", "{\"a\":\"valid\",\"b\":null}", 2, "invalid_arity", 0),
      (
        "starts_with(a,length(b))", "{\"a\":\"valid\",\"b\":null}", 4, "invalid_type",
        14,
      ),
      (
        "not_null(a,ends_with(a,b))", "{\"a\":0,\"b\":\"Moon\"}", 5, "invalid_type",
        11,
      ),
    ] {
    let input = @json.parse(text)
    for budget in [required - 1, required, required + 1] {
      let limits = {
        ..@jmespath.default_limits(),
        max_steps: budget,
        max_results: 0,
      }
      let query = @jmespath.compile(source, limits~)
      let error = try {
        query.search(input) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.offset))
      }
      assert_eq(
        error,
        Some((if budget < required { "limit_exceeded" } else { code }, offset)),
      )
    }
  }
  assert_affix_work(
    "a | ends_with(a,b)",
    @json.parse("{\"a\":\"tail月😀\",\"b\":\"月😀\"}"),
    Json::string("wrong"),
    5,
    Json::boolean(true),
  )
  // A true numeric zero skips the malformed call in the unevaluated branch.
  assert_affix_work(
    "a || starts_with()",
    Json::number(0.0),
    Json::null(),
    2,
    Json::number(0.0),
  )
}

///|
test "affix compiled queries and batches recover after rejected argument types" {
  let source = "starts_with(a,b)"
  let limits = { ..@jmespath.default_limits(), max_steps: 3, max_results: 0, }
  let query = @jmespath.compile(source, limits~)
  let invalid = @json.parse("{\"a\":0,\"b\":\"月😀\"}")
  let valid = @json.parse("{\"a\":\"月😀tail\",\"b\":\"月😀\"}")
  let mismatch = @json.parse("{\"a\":\"é\",\"b\":\"e\\u0301\"}")
  let error = try {
    query.search(invalid) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some((d.code, d.offset))
  }
  assert_eq(error, Some(("invalid_type", 0)))
  assert_eq(query.search(valid), Json::boolean(true))
  assert_eq(query.search(mismatch), Json::boolean(false))
  assert_eq(query.search(valid), Json::boolean(true))
  let requests = Json::array([
    @json.parse("{\"expression\":\"@\",\"data\":\"before\"}"),
    Json::object(Map([("expression", Json::string(source)), ("data", invalid)])),
    Json::object(Map([("expression", Json::string(source)), ("data", valid)])),
    Json::object(
      Map([("expression", Json::string(source)), ("data", mismatch)]),
    ),
    @json.parse("{\"expression\":\"@\",\"data\":\"after\"}"),
  ])
  guard @jmespath.search_batch(requests, limits~) is Array(replies) else {
    fail("expected isolated affix replies")
  }
  assert_eq(replies.length(), 5)
  assert_eq(replies[0], @json.parse("{\"ok\":true,\"result\":\"before\"}"))
  assert_eq(@jmespath.search("ok", replies[1]), Json::boolean(false))
  assert_eq(
    @jmespath.search("error.code", replies[1]),
    Json::string("invalid_type"),
  )
  assert_eq(@jmespath.search("error.offset", replies[1]), Json::number(0.0))
  assert_eq(replies[2], @json.parse("{\"ok\":true,\"result\":true}"))
  assert_eq(replies[3], @json.parse("{\"ok\":true,\"result\":false}"))
  assert_eq(replies[4], @json.parse("{\"ok\":true,\"result\":\"after\"}"))
}
