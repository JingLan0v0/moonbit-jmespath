///|
fn assert_logical_work(
  expression : String,
  text : String,
  required : Int32,
  expected : Json,
) -> Unit raise {
  let input = @json.parse(text)
  for adjustment in [-1, 0, 1] {
    let limits = {
      ..@jmespath.default_limits(),
      max_steps: required + adjustment,
    }
    let query = @jmespath.compile(expression, limits~)
    if adjustment < 0 {
      let actual = try {
        query.search(input) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.message))
      }
      assert_eq(
        actual,
        Some(("limit_exceeded", "evaluation exceeds max_steps")),
      )
    } else {
      assert_eq(query.search(input), expected)
    }
  }
}

///|
test "logical JSON operands preserve truthiness and exact work thresholds" {
  let cases = [
    ("a || b", "{\"a\":0,\"b\":\"fallback\"}", 2, "0"),
    ("a || b", "{\"a\":-0,\"b\":\"fallback\"}", 2, "0"),
    ("a && b", "{\"a\":0,\"b\":[false,null]}", 3, "[false,null]"),
    ("a || b", "{\"a\":false,\"b\":{\"x\":0}}", 3, "{\"x\":0}"),
    ("a && b", "{\"a\":false,\"b\":1}", 2, "false"),
    ("a || b", "{\"a\":null,\"b\":[]}", 3, "[]"),
    ("a && b", "{\"a\":null,\"b\":1}", 2, "null"),
    ("a || b", "{\"a\":\"\",\"b\":0}", 3, "0"),
    ("a && b", "{\"a\":\"\",\"b\":1}", 2, "\"\""),
    ("a || b", "{\"a\":[],\"b\":{\"x\":0}}", 3, "{\"x\":0}"),
    ("a && b", "{\"a\":[],\"b\":1}", 2, "[]"),
    ("a || b", "{\"a\":{},\"b\":[0]}", 3, "[0]"),
    ("a && b", "{\"a\":{},\"b\":1}", 2, "{}"),
    ("a || b", "{\"a\":[null],\"b\":false}", 2, "[null]"),
    ("a && b", "{\"a\":{\"x\":null},\"b\":\"kept\"}", 3, "\"kept\""),
    ("!a", "{\"a\":0,\"b\":false}", 2, "false"),
    ("!a", "{\"a\":{},\"b\":true}", 2, "true"),
    ("!!a", "{\"a\":0,\"b\":false}", 3, "true"),
    ("a || contains(a,b)", "{\"a\":0,\"b\":[]}", 2, "0"),
    ("a && contains(a,b)", "{\"a\":false,\"b\":[]}", 2, "false"),
  ]
  for (expression, text, required, expected) in cases {
    assert_logical_work(expression, text, required, @json.parse(expected))
  }
}

///|
test "pipe rebinding and entered call errors preserve budget priority and batch recovery" {
  let cases = [
    ("a | b", "{\"a\":{\"b\":[false,0]},\"b\":\"wrong\"}", 3, "[false,0]"),
    (
      "a | @", "{\"a\":{\"b\":[false,0]},\"b\":\"wrong\"}", 3, "{\"b\":[false,0]}",
    ),
    (
      "a | (a || b)", "{\"a\":{\"a\":[],\"b\":{\"x\":7}},\"b\":\"wrong\"}", 5, "{\"x\":7}",
    ),
    ("(a || b) | a", "{\"a\":false,\"b\":{\"a\":\"pipe\"}}", 5, "\"pipe\""),
    (
      "a | (a == b)", "{\"a\":{\"a\":\"月😀\",\"b\":\"月😀\"},\"b\":false}",
      9, "true",
    ),
    (
      "a | contains(a,b)", "{\"a\":{\"a\":[1,2],\"b\":2},\"b\":false}", 9, "true",
    ),
  ]
  for (expression, text, required, expected) in cases {
    assert_logical_work(expression, text, required, @json.parse(expected))
  }
  let expression = "a && contains(a,b)"
  let invalid = @json.parse("{\"a\":0,\"b\":[]}")
  let skipped = @json.parse("{\"a\":false,\"b\":[]}")
  for (budget, expected_code) in [(4, "limit_exceeded"), (5, "invalid_type")] {
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
    let query = @jmespath.compile(expression, limits~)
    let actual = try {
      query.search(invalid) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.offset))
    }
    assert_eq(actual, Some((expected_code, 5)))
    assert_eq(query.search(skipped), Json::boolean(false))
    let request = Json::object(
      Map([("expression", Json::string(expression)), ("data", invalid)]),
    )
    let requests = Json::array([
      @json.parse("{\"expression\":\"@\",\"data\":\"before\"}"),
      request,
      @json.parse("{\"expression\":\"@\",\"data\":\"after\"}"),
    ])
    guard @jmespath.search_batch(requests, limits~) is Array(replies) else {
      fail("expected batch replies")
    }
    assert_eq(replies[0], @json.parse("{\"ok\":true,\"result\":\"before\"}"))
    assert_eq(
      @jmespath.search("error.code", replies[1]),
      Json::string(expected_code),
    )
    assert_eq(@jmespath.search("error.offset", replies[1]), Json::number(5.0))
    assert_eq(replies[2], @json.parse("{\"ok\":true,\"result\":\"after\"}"))
  }
}
