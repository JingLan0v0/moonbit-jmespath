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
test "numeric field filters preserve comparison and budget boundaries" {
  let rows = "[{\"k\":-1},{\"k\":0},{\"k\":2},{\"k\":\"3\"},{},null]"
  for
    (op, size, expected) in [
      ("<", 1, "[-1]"),
      ("<=", 2, "[-1,0]"),
      (">", 1, "[2]"),
      (">=", 2, "[0,2]"),
    ] {
    let expr = "[?k " + op + " `0`].k"
    assert_function_work(expr, rows, 21 + 3 * size, expected)
    assert_result_work(expr, rows, 2 * size, expected)
  }
}

///|
test "nested projections preserve false and zero and charge missing fields" {
  let rows =
    #|[{"a":{"b":false}},{"a":1},{"a":{}},{"a":{"b":0}},{"a":{"b":null}},null,{}]
  assert_function_work("[*].a.b", rows, 38, "[false,0]")
  assert_result_work("[*].a.b", rows, 2, "[false,0]")
  let data = @json.parse(rows)
  for
    (steps, message) in [
      (7, "evaluation exceeds max_steps"),
      (8, "evaluation exceeds max_results"),
      (38, "evaluation exceeds max_results"),
    ] {
    let limits = {
      ..@jmespath.default_limits(),
      max_steps: steps,
      max_results: 0,
    }
    let error = try {
      @jmespath.search("[*].a.b", data, limits~) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.message)
    }
    assert_eq(error, Some(message))
  }
}

///|
test "string membership charges both visits and the larger UTF-16 width" {
  assert_function_work(
    "contains(a,b)", "{\"a\":[null,\"abc\",\"😀\",[]],\"b\":\"😀\"}", 14, "true",
  )
  assert_function_work(
    "contains(a,b)", "{\"a\":[\"\",{},\"月\"],\"b\":\"😀\"}", 13, "false",
  )
  assert_function_work(
    "contains(a,b)", "{\"a\":[\"\",\"later\"],\"b\":\"\"}", 5, "true",
  )
}

///|
test "map keeps missing field positions and owns the outer result array" {
  let raw = "[{\"id\":1},{},null,{\"id\":false}]"
  let expected = "[1,null,null,false]"
  assert_function_work("map(&id, @)", raw, 6, expected)
  assert_result_work("map(&id, @)", raw, 4, expected)
  assert_function_work("map(&@, @)", raw, 6, raw)
  assert_result_work("map(&@, @)", raw, 4, raw)
  let source = @json.parse(raw)
  guard @jmespath.search("map(&@, @)", source) is Array(items) else {
    fail("array expected")
  }
  items.clear()
  assert_eq(source, @json.parse(raw))
}

///|
test "field filters distinguish zero from empty values and charge projected nulls" {
  let raw =
    #|[{"ok":0,"id":7},{"ok":false},{"ok":[]},{"ok":{}},{"ok":true},null]
  assert_function_work("[?ok].id", raw, 15, "[7]")
  assert_result_work("[?ok].id", raw, 3, "[7]")
  assert_function_work("[?ok].id", "[{},0,null,{\"ok\":null}]", 7, "[]")
}

///|
test "merge owns its dense copy and charges only new keys" {
  let raw =
    #|{"a":{"z":1,"b":2,"a":3,"c":4,"d":5,"e":6,"f":7,"g":8},"b":{"z":9,"h":10}}
  let expected =
    #|{"z":9,"b":2,"a":3,"c":4,"d":5,"e":6,"f":7,"g":8,"h":10}
  assert_function_work("merge(a,b)", raw, 13, expected)
  assert_result_work("merge(a,b)", raw, 9, expected)
  let source = @json.parse(raw)
  let output = @jmespath.search("merge(a,b)", source)
  assert_eq(output.stringify(), expected)
  guard output is Object(fields) else { fail("object expected") }
  fields.clear()
  assert_eq(source, @json.parse(raw))
  let sparse : Map[String, Json] = Map([], capacity=65536)
  for i in 0..<8 {
    sparse[i.to_string()] = Json::null()
  }
  guard @jmespath.search("merge(@)", Json::object(sparse)) is Object(other) else {
    fail("object expected")
  }
  assert_true(other.capacity() < 65536)
  assert_eq(other.length(), 8)
}

///|
test "ordinary functions preserve null distinction and scalar length work" {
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
test "length preserves the budget across BMP prefixes and supplementary tails" {
  let prefix = "中文é".repeat(80)
  assert_function_work(
    "length(@)",
    Json::string(prefix).stringify(),
    242,
    "240",
  )
  let mixed = prefix + "😀e\u0301"
  assert_function_work("length(@)", Json::string(mixed).stringify(), 245, "243")
  let pairs = Json::string("😀".repeat(4096)).stringify()
  assert_function_work("length(@)", pairs, 4098, "4096")
}

///|
test "to_number charges the valid prefix and exactly one invalid scalar" {
  for
    (s, steps, expected) in [
      ("-4.5e+2", 9, "-450"),
      ("123😀456", 6, "null"),
      ("月123", 3, "null"),
      ("123_456", 6, "null"),
      ("+.", 4, "null"),
      ("", 2, "null"),
    ] {
    assert_function_work(
      "to_number(@)",
      Json::string(s).stringify(),
      steps,
      expected,
    )
  }
}

///|
test "nested function and pipe costs compose with eagerly evaluated arguments" {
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

///|
fn assert_result_work(
  expression : String,
  text : String,
  required : Int32,
  expected : String,
) -> Unit raise {
  let input = @json.parse(text)
  for adjustment in [-1, 0, 1] {
    let limits = {
      ..@jmespath.default_limits(),
      max_results: required + adjustment,
    }
    let query = @jmespath.compile(expression, limits~)
    if adjustment < 0 {
      let error = try {
        query.search(input) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.message))
      }
      assert_eq(
        error,
        Some(("limit_exceeded", "evaluation exceeds max_results")),
      )
    } else {
      assert_eq(query.search(input), @json.parse(expected))
    }
  }
}

///|
test "string ordering charges a shared BMP prefix before comparing scalars" {
  let prefix = "月光".repeat(2048)
  let low = Json::string(prefix + "a")
  let high = Json::string(prefix + "b")
  assert_function_work(
    "max(@)",
    Json::array([high, low]).stringify(),
    4102,
    high.stringify(),
  )
  let pair = "[\"月😀\",\"月\\ue000\"]"
  assert_function_work("sort(@)", pair, 13, "[\"月\\ue000\",\"月😀\"]")
  assert_function_work("max(@)", pair, 7, "\"月😀\"")
  assert_function_work("min(@)", pair, 7, "\"月\\ue000\"")
  assert_function_work(
    "sort(@)", "[\"月光\",\"月\"]", 13, "[\"月\",\"月光\"]",
  )
  assert_function_work("max(@)", "[\"月é\",\"月星\"]", 7, "\"月星\"")
}

///|
test "keys and values keep insertion order and check the result budget first" {
  let text = "{\"z\":null,\"月\":false,\"a\":[1,2],\"😀\":{\"v\":0}}"
  assert_result_work("keys(@)", text, 4, "[\"z\",\"月\",\"a\",\"😀\"]")
  assert_result_work("values(@)", text, 4, "[null,false,[1,2],{\"v\":0}]")
  assert_function_work("keys(@)", "{}", 2, "[]")
  assert_function_work("values(@)", "{}", 2, "[]")
}

///|
test "compact arrays charge each numeric prefix and resume at the first other value" {
  let raw = "[0,1,2,3,4,5,6,7]"
  assert_function_work(
    "to_string(@)",
    raw,
    2 + 2 + 8 * 33,
    Json::string(raw).stringify(),
  )
  let mixed = "[0,1,2,3,4,5,6,7,null,[8]]"
  assert_function_work(
    "to_string(@)",
    mixed,
    2 + 2 + 8 * 33 + 6 + 1 + 2 + 33,
    Json::string(mixed).stringify(),
  )
}

///|
test "wildcards charge skipped nulls but emit only present values" {
  let raw = "[{\"id\":0},null,{},{\"id\":null},{\"id\":false},{\"id\":[]}]"
  assert_function_work("[*].id", raw, 21, "[0,false,[]]")
  assert_result_work("[*].id", raw, 3, "[0,false,[]]")
  assert_function_work("[*]", "[null,0,false,null]", 7, "[0,false]")
  assert_result_work("[*]", "[null,0,false,null]", 2, "[0,false]")
  let data = @json.parse(raw)
  for
    (steps, message) in [
      (5, "evaluation exceeds max_steps"),
      (6, "evaluation exceeds max_results"),
      (21, "evaluation exceeds max_results"),
    ] {
    let limits = {
      ..@jmespath.default_limits(),
      max_steps: steps,
      max_results: 0,
    }
    let error = try {
      @jmespath.search("[*].id", data, limits~) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.message)
    }
    assert_eq(error, Some(message))
  }
}

///|
test "sort and sort_by preserve exact work and result boundaries" {
  let cases = [
    ("sort(@)", "[3,0,2,1]", 27, "[0,1,2,3]"),
    ("sort(@)", "[\"d\",\"a\",\"c\",\"b\"]", 32, "[\"a\",\"b\",\"c\",\"d\"]"),
    (
      "sort_by(@, &k)", "[{\"id\":0,\"k\":3},{\"id\":1,\"k\":0},{\"id\":2,\"k\":2},{\"id\":3,\"k\":1}]",
      31, "[{\"id\":1,\"k\":0},{\"id\":3,\"k\":1},{\"id\":2,\"k\":2},{\"id\":0,\"k\":3}]",
    ),
    (
      "sort_by(@, &k)", "[{\"id\":0,\"k\":\"d\"},{\"id\":1,\"k\":\"a\"},{\"id\":2,\"k\":\"c\"},{\"id\":3,\"k\":\"b\"}]",
      36, "[{\"id\":1,\"k\":\"a\"},{\"id\":3,\"k\":\"b\"},{\"id\":2,\"k\":\"c\"},{\"id\":0,\"k\":\"d\"}]",
    ),
  ]
  for (expression, text, required, expected) in cases {
    assert_function_work(expression, text, required, expected)
    assert_result_work(expression, text, 4, expected)
  }
}

///|
test "extrema by field or identity charge all keys before validating their types" {
  let rows = "[{\"k\":2,\"pos\":0},{\"k\":2,\"pos\":1},{\"k\":1}]"
  assert_function_work("max_by(@, &k)", rows, 10, "{\"k\":2,\"pos\":0}")
  assert_function_work("min_by(@, &k)", rows, 10, "{\"k\":1}")
  assert_function_work("min_by(@, &@)", "[3,1,2]", 10, "1")
  let invalid = @json.parse("[{},null,{\"k\":3}]")
  for name in ["sort_by", "min_by", "max_by"] {
    for (max_steps, code) in [(4, "limit_exceeded"), (5, "invalid_type")] {
      let limits = { ..@jmespath.default_limits(), max_steps, }
      let actual = try {
        @jmespath.search(name + "(@, &k)", invalid, limits~) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some(d.code)
      }
      assert_eq(actual, Some(code))
    }
  }
}

///|
test "numeric extrema charge validation before comparisons" {
  assert_function_work("max(@)", "[5,5,-2]", 7, "5")
  assert_function_work("min(@)", "[5,5,-2]", 7, "-2")
  for budget in [4, 5] {
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
    let data = @json.parse("[1,2,false]")
    let code = try {
      @jmespath.search("max(@)", data, limits~) |> ignore
      ""
    } catch {
      @jmespath.JmesPathError(d) => d.code
    }
    assert_eq(code, if budget == 4 { "limit_exceeded" } else { "invalid_type" })
  }
}

///|
test "reverse preserves surrogate pairs at the ASCII suffix boundary" {
  assert_function_work("reverse(@)", "\"a月😀abc\"", 9, "\"cba😀月a\"")
  assert_function_work("reverse(@)", "\"abc\"", 5, "\"cba\"")
  assert_function_work("reverse(@)", "\"\"", 2, "\"\"")
}

///|
test "wide merge charges overwritten and new keys separately" {
  let raw =
    #|{"a":{"a":1,"b":2},"b":{"b":3,"c":4,"d":5,"e":6,"f":7,"g":8,"h":9,"i":10}}
  let expected =
    #|{"a":1,"b":3,"c":4,"d":5,"e":6,"f":7,"g":8,"h":9,"i":10}
  assert_function_work("merge(a,b)", raw, 13, expected)
  assert_result_work("merge(a,b)", raw, 9, expected)
  assert_eq(
    @jmespath.search("merge(a,b)", @json.parse(raw)).stringify(),
    expected,
  )
}
