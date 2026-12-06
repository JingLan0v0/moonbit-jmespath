///|
fn assert_function_work(
  expression : String,
  text : String,
  required : Int32,
  expected : String,
) -> Unit raise {
  let input = @json.parse(text)
  for adjustment in [-1, 0, 1] {
    let limits = {
      ..@jmespath.default_limits(),
      max_steps: required + adjustment,
    }
    let query = @jmespath.compile(expression, limits~)
    if adjustment < 0 {
      let error = try {
        query.search(input) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.message))
      }
      assert_eq(error, Some(("limit_exceeded", "evaluation exceeds max_steps")))
    } else {
      assert_eq(query.search(input), @json.parse(expected))
    }
  }
}

///|
test "ordinary functions preserve null distinction and scalar length work" {
  // A call and its two evaluated arguments cost three steps. Only null is
  // skipped by not_null; its behavior differs from the logical OR operator.
  let cases = [
    ("a || length()", "{\"a\":0,\"b\":null}", 2, "0"),
    ("not_null(a,b)", "{\"a\":0,\"b\":false}", 3, "0"),
    ("not_null(a,b)", "{\"a\":false,\"b\":[9]}", 3, "false"),
    ("not_null(a,b)", "{\"a\":\"\",\"b\":[9]}", 3, "\"\""),
    ("not_null(a,b)", "{\"a\":[],\"b\":[9]}", 3, "[]"),
    ("not_null(a,b)", "{\"a\":{},\"b\":[9]}", 3, "{}"),
    ("not_null(a,b)", "{\"a\":null,\"b\":[9]}", 3, "[9]"),
    ("not_null(a,b)", "{\"a\":null,\"b\":null}", 3, "null"),
    ("type(a)", "{\"a\":\"月😀\",\"b\":null}", 2, "\"string\""),
    ("type(a)", "{\"a\":{\"nested\":[1,{},null]},\"b\":null}", 2, "\"object\""),
    ("length(a)", "{\"a\":[null,{},[1,2]],\"b\":null}", 2, "3"),
    (
      "length(a)", "{\"a\":{\"月😀\":null,\"other\":[1,2]},\"b\":null}", 2, "2",
    ),
    ("length(a)", "{\"a\":\"\",\"b\":null}", 2, "0"),
    ("length(a)", "{\"a\":\"😀\",\"b\":null}", 3, "1"),
    ("length(a)", "{\"a\":\"月😀e\\u0301\",\"b\":null}", 6, "4"),
    ("length(a)", "{\"a\":\"\\r\\n\",\"b\":null}", 4, "2"),
  ]
  for (expression, text, required, expected) in cases {
    assert_function_work(expression, text, required, expected)
  }
}

///|
test "nested function and pipe costs compose with eagerly evaluated arguments" {
  // Function/field nodes cost one each; string length adds one per Unicode
  // scalar. Array/object lengths use their stored sizes without walking values.
  let cases = [
    (
      "type(length(a))", "{\"a\":\"月😀e\\u0301\",\"b\":null}", 7, "\"number\"",
    ),
    ("length(type(a))", "{\"a\":null,\"b\":null}", 7, "4"),
    ("length(type(a))", "{\"a\":false,\"b\":null}", 10, "7"),
    ("not_null(a,length(b))", "{\"a\":0,\"b\":\"月😀\"}", 6, "0"),
    ("not_null(a,length(b))", "{\"a\":null,\"b\":\"月😀\"}", 6, "2"),
    ("not_null(a,length(b))", "{\"a\":[],\"b\":\"moon\"}", 8, "[]"),
    ("not_null(length(a),length(b))", "{\"a\":\"\",\"b\":\"月😀\"}", 7, "0"),
    (
      "not_null(type(a),length(b))", "{\"a\":false,\"b\":\"abc\"}", 8, "\"boolean\"",
    ),
    (
      "a | type(length(@))", "{\"a\":\"月😀\",\"b\":\"wrong\"}", 7, "\"number\"",
    ),
    (
      "not_null(a,b) | length(@)", "{\"a\":null,\"b\":\"月😀e\\u0301\"}", 10,
      "4",
    ),
    (
      "a | not_null(a,b)", "{\"a\":{\"a\":null,\"b\":[0]},\"b\":\"wrong\"}", 5, "[0]",
    ),
    (
      "a | not_null(length(a),length(b))", "{\"a\":{\"a\":\"\",\"b\":\"月😀\"},\"b\":false}",
      9, "0",
    ),
    ("not_null(a,b) | type(@)", "{\"a\":{},\"b\":[9]}", 6, "\"object\""),
    ("length(a) == length(b)", "{\"a\":\"😀\",\"b\":\"x\"}", 8, "true"),
  ]
  for (expression, text, required, expected) in cases {
    assert_function_work(expression, text, required, expected)
  }
}

///|
test "eager nested errors preserve budget priority and per search recovery" {
  // Argument expressions finish before the enclosing arity/type check.
  for
    (source, text, steps, code, offset) in [
      ("a || length()", "{\"a\":{},\"b\":null}", 2, "limit_exceeded", 0),
      ("a || length()", "{\"a\":{},\"b\":null}", 3, "invalid_arity", 5),
      ("length(a,length(b))", "{\"a\":0,\"b\":null}", 3, "limit_exceeded", 9),
      ("length(a,length(b))", "{\"a\":0,\"b\":null}", 4, "invalid_type", 9),
      ("not_null(a,length())", "{\"a\":0,\"b\":null}", 2, "limit_exceeded", 0),
      ("not_null(a,length())", "{\"a\":0,\"b\":null}", 3, "invalid_arity", 11),
      ("length()", "{\"a\":null,\"b\":null}", 1, "invalid_arity", 0),
      ("not_null()", "{\"a\":null,\"b\":null}", 1, "invalid_arity", 0),
      ("type(a,b)", "{\"a\":0,\"b\":null}", 3, "invalid_arity", 0),
    ] {
    let limits = { ..@jmespath.default_limits(), max_steps: steps, }
    let query = @jmespath.compile(source, limits~)
    let input = @json.parse(text)
    let error = try {
      query.search(input) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.offset))
    }
    assert_eq(error, Some((code, offset)))
  }
  let expression = "not_null(a,length(b))"
  let invalid = @json.parse("{\"a\":0,\"b\":false}")
  let valid = @json.parse("{\"a\":0,\"b\":\"\"}")
  let exhausted = @json.parse("{\"a\":0,\"b\":\"月😀\"}")
  // Even a non-null first argument cannot suppress the second call's error.
  for
    (budget, code) in [
      (3, "limit_exceeded"),
      (4, "invalid_type"),
      (5, "invalid_type"),
    ] {
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
    let query = @jmespath.compile(expression, limits~)
    let error = try {
      query.search(invalid) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.offset))
    }
    assert_eq(error, Some((code, 11)))
    if budget >= 4 {
      assert_eq(query.search(valid), Json::number(0.0))
      let error = try {
        query.search(exhausted) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.offset))
      }
      assert_eq(error, Some(("limit_exceeded", 11)))
      assert_eq(query.search(valid), Json::number(0.0))
      let requests = Json::array([
        @json.parse("{\"expression\":\"@\",\"data\":\"before\"}"),
        Json::object(
          Map([("expression", Json::string(expression)), ("data", invalid)]),
        ),
        Json::object(
          Map([("expression", Json::string(expression)), ("data", valid)]),
        ),
        Json::object(
          Map([("expression", Json::string(expression)), ("data", exhausted)]),
        ),
        @json.parse("{\"expression\":\"@\",\"data\":\"after\"}"),
      ])
      guard @jmespath.search_batch(requests, limits~) is Array(replies) else {
        fail("expected isolated function batch replies")
      }
      assert_eq(replies.length(), 5)
      assert_eq(replies[0], @json.parse("{\"ok\":true,\"result\":\"before\"}"))
      assert_eq(
        @jmespath.search("error.code", replies[1]),
        Json::string("invalid_type"),
      )
      assert_eq(
        @jmespath.search("error.offset", replies[1]),
        Json::number(11.0),
      )
      assert_eq(replies[2], @json.parse("{\"ok\":true,\"result\":0}"))
      assert_eq(
        @jmespath.search("error.code", replies[3]),
        Json::string("limit_exceeded"),
      )
      assert_eq(replies[4], @json.parse("{\"ok\":true,\"result\":\"after\"}"))
    }
  }
}
