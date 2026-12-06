///|
fn stringify_work_diagnostic(
  query : @jmespath.Compiled,
  data : Json,
) -> (String, String, Int32)? {
  try {
    query.search(data) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some((d.code, d.message, d.offset))
  }
}

///|
fn assert_stringify_work(
  source : String,
  data : Json,
  required : Int32,
  expected : Json,
) -> Unit raise {
  for budget in [required - 1, required, required + 1] {
    let limits = {
      ..@jmespath.default_limits(),
      max_steps: budget,
      max_results: 0,
    }
    let query = @jmespath.compile(source, limits~)
    if budget < required {
      guard stringify_work_diagnostic(query, data) is Some((code, message, _)) else {
        fail("expected serialization work exhaustion")
      }
      assert_eq(
        (code, message),
        ("limit_exceeded", "evaluation exceeds max_steps"),
      )
    } else {
      assert_eq(query.search(data), expected)
    }
  }
}

///|
test "to_string identity and compact JSON estimates have exact work boundaries" {
  for text in ["", "月😀", "\"\\/\n", "x".repeat(10000)] {
    assert_stringify_work(
      "to_string(@)",
      Json::string(text),
      2,
      Json::string(text),
    )
  }
  // Independent fixed accounting: null/Boolean 5, numbers without repr 32,
  // containers 2, each array child 1, and each member key/colon allowance 3.
  let cases = [
    (Json::null(), 7, "null"),
    (Json::boolean(false), 7, "false"),
    (Json::boolean(true), 7, "true"),
    (Json::number(1.0), 34, "1"),
    (Json::array([]), 4, "[]"),
    (Json::object(Map([])), 4, "{}"),
    (Json::array([Json::null()]), 10, "[null]"),
    (Json::array([Json::string("a")]), 8, "[\"a\"]"),
    (Json::object(Map([("x", Json::null())])), 15, "{\"x\":null}"),
    (Json::object(Map([("x", Json::number(1.0))])), 42, "{\"x\":1}"),
  ]
  for (data, required, text) in cases {
    assert_stringify_work("to_string(@)", data, required, Json::string(text))
  }
}

///|
test "to_string charges escaping and Unicode units while retaining numeric repr" {
  // Array 2 + child delimiter 1 + string quotes 2 + three UTF-16 units.
  assert_stringify_work(
    "to_string(@)",
    Json::array([Json::string("月😀")]),
    10,
    Json::string("[\"月😀\"]"),
  )
  // Object 2 + key (7 + 2) + member allowance 3 + string (2 + 128*6).
  let escaped = Json::object(
    Map([("payload", Json::string("\u0000".repeat(128)))]),
  )
  assert_stringify_work(
    "to_string(@)",
    escaped,
    786,
    Json::string("{\"payload\":\"" + "\\u0000".repeat(128) + "\"}"),
  )
  assert_stringify_work(
    "to_string(@)",
    Json::number(9007199254740992.0, repr="9007199254740993"),
    18,
    Json::string("9007199254740993"),
  )
  assert_stringify_work(
    "to_string(@)",
    Json::number(1.25, repr="1.2500"),
    8,
    Json::string("1.2500"),
  )
}

///|
test "to_string eager errors and work failures preserve compiled and batch recovery" {
  let data = @json.parse("{\"a\":0,\"b\":null}")
  for
    (source, budget, expected_code, expected_offset) in [
      ("to_string(a,b)", 2, "limit_exceeded", 0),
      ("to_string(a,b)", 3, "invalid_arity", 0),
      ("to_string(a,length(b))", 3, "limit_exceeded", 12),
      ("to_string(a,length(b))", 4, "invalid_type", 12),
    ] {
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
    let query = @jmespath.compile(source, limits~)
    guard stringify_work_diagnostic(query, data) is Some((code, _, offset)) else {
      fail("expected eager argument diagnostic")
    }
    assert_eq((code, offset), (expected_code, expected_offset))
  }
  let arguments = @json.parse("{\"a\":0,\"b\":[null]}")
  assert_stringify_work(
    "not_null(a,to_string(b))",
    arguments,
    12,
    Json::number(0.0),
  )
  assert_stringify_work("a || to_string(b)", arguments, 2, Json::number(0.0))
  let limits = { ..@jmespath.default_limits(), max_steps: 14, }
  let query = @jmespath.compile("to_string(@)", limits~)
  let payload = Json::object(Map([("x", Json::null())]))
  guard stringify_work_diagnostic(query, payload) is Some((code, message, _)) else {
    fail("expected reusable query exhaustion")
  }
  assert_eq((code, message), ("limit_exceeded", "evaluation exceeds max_steps"))
  assert_eq(query.search(Json::string("kept")), Json::string("kept"))
  assert_eq(query.search(Json::null()), Json::string("null"))
  let requests = Json::array([
    @json.parse("{\"expression\":\"@\",\"data\":\"before\"}"),
    Json::object(
      Map([("expression", Json::string("to_string(@)")), ("data", payload)]),
    ),
    @json.parse("{\"expression\":\"@\",\"data\":\"after\"}"),
  ])
  guard @jmespath.search_batch(requests, limits~) is Array(replies) else {
    fail("expected isolated serialization replies")
  }
  assert_eq(replies.length(), 3)
  assert_eq(replies[0], @json.parse("{\"ok\":true,\"result\":\"before\"}"))
  assert_eq(
    @jmespath.search("error.code", replies[1]),
    Json::string("limit_exceeded"),
  )
  assert_eq(replies[2], @json.parse("{\"ok\":true,\"result\":\"after\"}"))
}

///|
test "serialization shape and repr checks precede the new allocation work charge" {
  let mut value = Json::null()
  for _ in 0..<256 {
    value = Json::array([value])
  }
  // 256 * (array 2 + child delimiter 1) + null 5, then two AST visits.
  assert_stringify_work(
    "to_string(@)",
    value,
    775,
    Json::string("[".repeat(256) + "null" + "]".repeat(256)),
  )
  for budget in [3, 11] {
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
    let query = @jmespath.compile("to_string([@])", limits~)
    // The input is valid at depth 256. The evaluated list creates depth 257.
    // All three AST visits fit even at budget 3, so shape must fail first.
    guard stringify_work_diagnostic(query, value) is Some((code, message, _)) else {
      fail("expected intermediate serialization depth error")
    }
    assert_eq(
      (code, message),
      ("limit_exceeded", "JSON value exceeds depth 256"),
    )
    if budget == 11 {
      assert_eq(query.search(Json::string("")), Json::string("[\"\"]"))
    }
  }
  for budget in [1, 2, 34] {
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
    let query = @jmespath.compile("to_string(@)", limits~)
    for repr in ["1,2", "01", "2"] {
      guard stringify_work_diagnostic(query, Json::number(1.0, repr~))
        is Some((code, _, _)) else {
        fail("expected invalid representation")
      }
      assert_eq(code, "invalid_value")
    }
    if budget > 1 {
      assert_eq(query.search(Json::string("ok")), Json::string("ok"))
    }
  }
}
