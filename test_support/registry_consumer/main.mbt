///|
fn assert_work(
  source : String,
  text : String,
  required : Int32,
  expected : String,
) -> Unit raise {
  let data = @json.parse(text)
  for budget in [required - 1, required, required + 1] {
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
    let query = @jmespath.compile(source, limits~)
    if budget < required {
      let error = try {
        query.search(data) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.message))
      }
      assert_eq(error, Some(("limit_exceeded", "evaluation exceeds max_steps")))
    } else {
      assert_eq(query.search(data), @json.parse(expected))
    }
  }
}

///|
fn check_queries() -> Unit raise {
  let source = "people[?age >= `18`].name"
  let query = @jmespath.compile(source)
  assert_eq(query.source(), source)
  assert_eq(
    query.search(
      @json.parse(
        "{\"people\":[{\"name\":\"Ada\",\"age\":36},{\"name\":\"Lin\",\"age\":12}]}",
      ),
    ),
    @json.parse("[\"Ada\"]"),
  )
  assert_eq(query.search(@json.parse("{\"people\":[]}")), @json.parse("[]"))
  for
    (source, text, steps, expected) in [
      ("a == b", "{\"a\":[1,2],\"b\":[1,2]}", 6, "true"),
      ("a == b", "{\"a\":[1,2],\"b\":[0,2]}", 5, "false"),
      ("a == b", "{\"a\":[1],\"b\":[1,2]}", 4, "false"),
      ("a == b", "{\"a\":{\"x\":1,\"y\":2},\"b\":{\"y\":2,\"x\":1}}", 8, "true"),
      (
        "a == b", "{\"a\":{\"月😀\":\"ab\"},\"b\":{\"月😀\":\"ab\"}}", 10,
        "true",
      ),
      ("contains(a,b)", "{\"a\":[[1,2],[3,4]],\"b\":[3,4]}", 10, "true"),
      ("contains(a,b)", "{\"a\":[[1,2],[3,4]],\"b\":[1,2]}", 7, "true"),
      ("a == b", "{\"a\":[{},1],\"b\":[{},2]}", 6, "false"),
    ] {
    assert_work(source, text, steps, expected)
  }
  let child : Array[Json] = [Json::number(1.0)]
  let shared = Json::array([Json::array(child), Json::array(child)])
  let data = Json::object(Map([("a", shared), ("b", shared)]))
  let limits = { ..@jmespath.default_limits(), max_steps: 8, }
  let reusable = @jmespath.compile("a == b", limits~)
  assert_eq(reusable.search(data), Json::boolean(true))
  child.push(Json::number(2.0))
  let error = try {
    reusable.search(data) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(error, Some("limit_exceeded"))
  child.pop() |> ignore
  assert_eq(reusable.search(data), Json::boolean(true))
}

///|
fn check_logic() -> Unit raise {
  for
    (source, text, steps, expected) in [
      ("a || b", "{\"a\":0,\"b\":\"fallback\"}", 2, "0"),
      ("a && b", "{\"a\":0,\"b\":[false,null]}", 3, "[false,null]"),
      ("a && b", "{\"a\":[],\"b\":9}", 2, "[]"),
      ("a || contains(a,b)", "{\"a\":0,\"b\":[]}", 2, "0"),
      ("a | b", "{\"a\":{\"b\":[false,0]},\"b\":\"wrong\"}", 3, "[false,0]"),
      (
        "a | (a || b)", "{\"a\":{\"a\":[],\"b\":{\"x\":7}},\"b\":\"wrong\"}", 5,
        "{\"x\":7}",
      ),
      (
        "a | (a == b)", "{\"a\":{\"a\":\"月😀\",\"b\":\"月😀\"},\"b\":false}",
        9, "true",
      ),
    ] {
    assert_work(source, text, steps, expected)
  }
  for (steps, code) in [(4, "limit_exceeded"), (5, "invalid_type")] {
    let limits = { ..@jmespath.default_limits(), max_steps: steps, }
    let query = @jmespath.compile("a && contains(a,b)", limits~)
    let invalid = @json.parse("{\"a\":0,\"b\":[]}")
    let error = try {
      query.search(invalid) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.offset))
    }
    assert_eq(error, Some((code, 5)))
    assert_eq(
      query.search(@json.parse("{\"a\":false,\"b\":[]}")),
      Json::boolean(false),
    )
  }
}

///|
fn check_functions() -> Unit raise {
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
  for
    (source, text, steps, expected) in [
      ("not_null(a,b)", "{\"a\":false,\"b\":[9]}", 3, "false"),
      ("not_null(a,b)", "{\"a\":{},\"b\":[9]}", 3, "{}"),
      ("length(a)", "{\"a\":\"月😀e\\u0301\",\"b\":null}", 6, "4"),
      ("length(a)", "{\"a\":[null,{},[1,2]],\"b\":null}", 2, "3"),
      ("type(length(a))", "{\"a\":\"月😀\",\"b\":null}", 5, "\"number\""),
      ("not_null(a,length(b))", "{\"a\":0,\"b\":\"月😀\"}", 6, "0"),
      (
        "not_null(length(a),length(b))", "{\"a\":\"\",\"b\":\"月😀\"}", 7, "0",
      ),
      (
        "a | type(length(@))", "{\"a\":\"月😀\",\"b\":\"wrong\"}", 7, "\"number\"",
      ),
      ("not_null(a,b) | length(@)", "{\"a\":null,\"b\":\"月😀\"}", 8, "2"),
    ] {
    assert_work(source, text, steps, expected)
  }
  assert_work("a || length()", "{\"a\":0,\"b\":null}", 2, "0")
  let source = "not_null(a,length(b))"
  let invalid = @json.parse("{\"a\":0,\"b\":false}")
  let valid = @json.parse("{\"a\":0,\"b\":\"\"}")
  for (steps, code) in [(3, "limit_exceeded"), (4, "invalid_type")] {
    let limits = { ..@jmespath.default_limits(), max_steps: steps, }
    let query = @jmespath.compile(source, limits~)
    let error = try {
      query.search(invalid) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.offset))
    }
    assert_eq(error, Some((code, 11)))
    if steps == 4 {
      assert_eq(query.search(valid), Json::number(0.0))
      let requests = Json::array([
        @json.parse("{\"expression\":\"@\",\"data\":\"before\"}"),
        Json::object(
          Map([("expression", Json::string(source)), ("data", invalid)]),
        ),
        Json::object(
          Map([("expression", Json::string(source)), ("data", valid)]),
        ),
        @json.parse("{\"expression\":\"@\",\"data\":\"after\"}"),
      ])
      guard @jmespath.search_batch(requests, limits~) is Array(replies) else {
        fail("expected isolated function batch replies")
      }
      assert_eq(replies.length(), 4)
      assert_eq(replies[0], @json.parse("{\"ok\":true,\"result\":\"before\"}"))
      assert_eq(
        @jmespath.search("error.code", replies[1]),
        Json::string("invalid_type"),
      )
      assert_eq(replies[2], @json.parse("{\"ok\":true,\"result\":0}"))
      assert_eq(replies[3], @json.parse("{\"ok\":true,\"result\":\"after\"}"))
    }
  }
}

///|
fn check_string_conversion() -> Unit raise {
  for
    (source, text, steps, expected) in [
      (
        "reverse(a)", "{\"a\":\"月😀e\\u0301\",\"b\":null}", 7, "\"\\u0301e😀月\"",
      ),
      ("length(reverse(a))", "{\"a\":\"月😀e\\u0301\",\"b\":null}", 12, "4"),
      ("to_number(a)", "{\"a\":[0],\"b\":null}", 2, "null"),
      ("to_number(a)", "{\"a\":\"1😀9999\",\"b\":null}", 4, "null"),
      ("to_number(a)", "{\"a\":\"01\",\"b\":null}", 4, "null"),
      ("to_number(a)", "{\"a\":\" 125\\r\\n\\t\",\"b\":null}", 9, "125"),
      ("to_number(reverse(a))", "{\"a\":\"12😀\",\"b\":null}", 8, "null"),
      ("not_null(to_number(a),b)", "{\"a\":\"12x999\",\"b\":[0]}", 7, "[0]"),
    ] {
    assert_work(source, text, steps, expected)
  }
  let source = "type(to_number(a))"
  let limits = { ..@jmespath.default_limits(), max_steps: 8, }
  let query = @jmespath.compile(source, limits~)
  let valid = @json.parse("{\"a\":\"12\",\"b\":null}")
  for
    (text, code) in [
      ("{\"a\":\"1e999\",\"b\":null}", "invalid_value"),
      ("{\"a\":\"123456\",\"b\":null}", "limit_exceeded"),
    ] {
    let input = @json.parse(text)
    let error = try {
      query.search(input) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(error, Some(code))
    assert_eq(query.search(valid), Json::string("number"))
  }
  let negative_zero = @jmespath.search(
    "to_number(a)",
    @json.parse("{\"a\":\"-0\"}"),
  )
  assert_eq(@jmespath.stringify_bounded(negative_zero), "0")
  let explicit_zero = Json::object(Map([("a", Json::number(0.0, repr="-0"))]))
  assert_eq(
    @jmespath.stringify_bounded(@jmespath.search("to_number(a)", explicit_zero)),
    "-0",
  )
  let requests = @json.parse(
    "[{\"expression\":\"@\",\"data\":\"before\"},{\"expression\":\"type(to_number(a))\",\"data\":{\"a\":\"1e999\"}},{\"expression\":\"to_number(a)\",\"data\":{\"a\":\"-0\"}},{\"expression\":\"@\",\"data\":\"after\"}]",
  )
  guard @jmespath.search_batch(requests, limits~) is Array(replies) else {
    fail("expected isolated conversion batch replies")
  }
  assert_eq(replies.length(), 4)
  assert_eq(replies[0], @json.parse("{\"ok\":true,\"result\":\"before\"}"))
  assert_eq(
    @jmespath.search("error.code", replies[1]),
    Json::string("invalid_value"),
  )
  assert_eq(
    @jmespath.stringify_bounded(@jmespath.search("result", replies[2])),
    "0",
  )
  assert_eq(replies[3], @json.parse("{\"ok\":true,\"result\":\"after\"}"))
}

///|
fn check_long_conversion() -> Unit raise {
  let cancelled = "0." + "0".repeat(100000) + "1e100001"
  assert_eq(
    @jmespath.search("to_number(@)", Json::string(cancelled)),
    Json::number(1.0),
  )
  assert_eq(
    @jmespath.search_json("value", "{\"value\":" + cancelled + "}"),
    Json::number(1.0),
  )
  assert_eq(
    @jmespath.stringify_bounded(Json::number(1.0, repr=cancelled)),
    cancelled,
  )
  let forged = try {
    @jmespath.stringify_bounded(Json::number(0.1, repr=cancelled)) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(forged, Some("invalid_value"))
  let short_integer = "9007199254740993"
  assert_eq(
    @jmespath.stringify_bounded(
      @jmespath.search(
        "to_number(@)",
        Json::string(" ".repeat(1024) + short_integer),
      ),
    ),
    short_integer,
  )
  let prefix = "0." + "0".repeat(65227)
  let first = prefix + "1e655360"
  let second = "0." + "0".repeat(65520) + "1e6553600000"
  for text in [first, second, "-" + first] {
    let input = Json::object(Map([("a", Json::string(text))]))
    let valid = @json.parse("{\"a\":\"1\"}")
    for budget in [text.length() + 2, text.length() + 3, text.length() + 4] {
      let limits = { ..@jmespath.default_limits(), max_steps: budget, }
      let query = @jmespath.compile("type(to_number(a))", limits~)
      let error = try {
        query.search(input) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some(d.code)
      }
      assert_eq(
        error,
        Some(
          if budget < text.length() + 3 {
            "limit_exceeded"
          } else {
            "invalid_value"
          },
        ),
      )
      assert_eq(query.search(valid), Json::string("number"))
    }
  }
  for
    (text, expected) in [
      (prefix + "1e65228", "1"),
      (prefix + "1e-6553600000", "0"),
      (prefix + "17976931348623158e65536", "1.7976931348623157e308"),
      (prefix + "24703282292062328e64904", "5e-324"),
      (first + "e0", "null"),
    ] {
    assert_work(
      "to_number(a)",
      "{\"a\":\"" + text + "\"}",
      text.length() + 2,
      expected,
    )
  }
  assert_work(
    "to_number(a)",
    "{\"a\":\"" + first + "x99\"}",
    first.length() + 3,
    "null",
  )
}

///|
fn check_number_normalization() -> Unit raise {
  let zeros = "0".repeat(1100)
  let middle_dot = "12.5" + zeros + "e1"
  // Exercise both retained slices, no original dot, a dot before the first
  // retained digit, and a dot after the last retained digit respectively.
  for
    (text, expected) in [
      (middle_dot, 125.0),
      ("12325" + zeros + "e-1102", 123.25),
      ("0." + zeros + "12325e1103", 123.25),
      ("125." + zeros, 125.0),
    ] {
    let input = Json::object(Map([("a", Json::string(text))]))
    assert_eq(@jmespath.search("to_number(a)", input), Json::number(expected))
    assert_eq(
      @jmespath.search_json("value", "{\"value\":" + text + "}"),
      Json::number(expected),
    )
  }
  assert_work(
    "to_number(a)",
    "{\"a\":\"" + middle_dot + "\"}",
    middle_dot.length() + 2,
    "125",
  )
  assert_work(
    "to_number(a)",
    "{\"a\":\"" + middle_dot + "x99\"}",
    middle_dot.length() + 3,
    "null",
  )
  let error = try {
    @jmespath.search_json("value", "{\"value\":" + middle_dot + "x99}")
    |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(error, Some("invalid_json"))
}

///|
fn check_batch() -> Unit raise {
  let requests = Json::array([
    @json.parse("{\"expression\":\"@\",\"data\":\"before\"}"),
    Json::object(
      Map([
        ("expression", Json::string("!".repeat(4000) + "@")),
        ("data", Json::null()),
      ]),
    ),
    @json.parse("{\"expression\":\"@\",\"data\":\"after\"}"),
  ])
  guard @jmespath.search_batch(requests) is Array(replies) else {
    fail("expected isolated batch replies")
  }
  assert_eq(replies.length(), 3)
  assert_eq(replies[0], @json.parse("{\"ok\":true,\"result\":\"before\"}"))
  assert_eq(@jmespath.search("ok", replies[1]), Json::boolean(false))
  assert_eq(
    @jmespath.search("error.code", replies[1]),
    Json::string("limit_exceeded"),
  )
  assert_eq(replies[2], @json.parse("{\"ok\":true,\"result\":\"after\"}"))
  assert_eq(
    @jmespath.parse_json_bounded(
      @jmespath.stringify_bounded(Json::array(replies)),
    ),
    Json::array(replies),
  )
}

///|
fn check_join_output_domain() -> Unit raise {
  let left = "x".repeat(65534)
  let expected = left + "😀y"
  assert_eq(expected.length(), 65537)
  let input = Json::object(
    Map([
      ("a", Json::string("😀")),
      ("b", Json::array([Json::string(left), Json::string("y")])),
    ]),
  )
  let limits = { ..@jmespath.default_limits(), max_steps: 5, max_results: 0, }
  let query = @jmespath.compile("join(a,b)", limits~)
  assert_eq(query.search(input), Json::string(expected))
  assert_work(
    "length(join(a,b))", "{\"a\":\"😀\",\"b\":[\"月\",\"x\"]}", 9, "3",
  )
  // The engine's raw string limit is 16Mi UTF-16 units, rather than the
  // smaller domain of the independent model. type avoids flattening output.
  let separator = "😀".repeat(262144)
  assert_eq(32 * separator.length(), 16777216)
  for count in [33, 34] {
    let data = Json::object(
      Map([
        ("a", Json::string(separator)),
        ("b", Json::array(Array::make(count, Json::string("")))),
      ]),
    )
    let limits = {
      ..@jmespath.default_limits(),
      max_steps: count + 4,
      max_results: 0,
    }
    let query = @jmespath.compile("type(join(a,b))", limits~)
    if count == 33 {
      assert_eq(query.search(data), Json::string("string"))
    } else {
      let error = try {
        query.search(data) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.message, d.offset))
      }
      assert_eq(
        error,
        Some(("limit_exceeded", "join exceeds string size budget", 5)),
      )
    }
  }
}

///|
fn check_string_affixes() -> Unit raise {
  // One small composition distinguishes exact scalar sequences from
  // normalization/grapheme grouping, and retains a NUL suffix.
  assert_work(
    "[starts_with(a,'👩‍'),ends_with(b,`\"\\u0000\"`),starts_with(b,'é')]",
    "{\"a\":\"👩‍💻\",\"b\":\"e\\u0301\\u0000\"}", 10, "[true,true,false]",
  )
  let needle = "月😀".repeat(21845) + "x"
  assert_eq(needle.length(), 65536)
  let limits = { ..@jmespath.default_limits(), max_steps: 3, max_results: 0, }
  let query = @jmespath.compile("starts_with(a,b)", limits~)
  let long = Json::object(
    Map([("a", Json::string(needle + "tail")), ("b", Json::string(needle))]),
  )
  assert_eq(query.search(long), Json::boolean(true))
  let nested = Json::object(
    Map([("a", Json::number(0.0)), ("b", Json::null())]),
  )
  for (budget, code) in [(3, "limit_exceeded"), (4, "invalid_type")] {
    let limits = {
      ..@jmespath.default_limits(),
      max_steps: budget,
      max_results: 0,
    }
    let query = @jmespath.compile("starts_with(a,length(b))", limits~)
    let error = try {
      query.search(nested) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.offset))
    }
    assert_eq(error, Some((code, 14)))
  }
  let requests = @json.parse(
    "[{\"expression\":\"@\",\"data\":\"before\"},{\"expression\":\"starts_with(a,b)\",\"data\":{\"a\":0,\"b\":\"月😀\"}},{\"expression\":\"starts_with(a,b)\",\"data\":{\"a\":\"月😀tail\",\"b\":\"月😀\"}},{\"expression\":\"@\",\"data\":\"after\"}]",
  )
  guard @jmespath.search_batch(requests, limits~) is Array(replies) else {
    fail("expected isolated string affix replies")
  }
  assert_eq(replies.length(), 4)
  assert_eq(replies[0], @json.parse("{\"ok\":true,\"result\":\"before\"}"))
  assert_eq(
    @jmespath.search("error.code", replies[1]),
    Json::string("invalid_type"),
  )
  assert_eq(@jmespath.search("error.offset", replies[1]), Json::number(0.0))
  assert_eq(replies[2], @json.parse("{\"ok\":true,\"result\":true}"))
  assert_eq(replies[3], @json.parse("{\"ok\":true,\"result\":\"after\"}"))
}

///|
fn check_serialization_work() -> Unit raise {
  // String identity costs only two AST visits. Non-strings additionally pay
  // the conservative compact JSON estimate, including caller-supplied repr.
  for
    (input, required, expected) in [
      (Json::string("月😀"), 2, Json::string("月😀")),
      (Json::array([Json::null()]), 10, Json::string("[null]")),
      (
        Json::object(Map([("x", Json::null())])),
        15,
        Json::string("{\"x\":null}"),
      ),
      (Json::number(0.0, repr="-0"), 4, Json::string("-0")),
    ] {
    for budget in [required - 1, required, required + 1] {
      let limits = { ..@jmespath.default_limits(), max_steps: budget, }
      let query = @jmespath.compile("to_string(@)", limits~)
      if budget < required {
        let error = try {
          query.search(input) |> ignore
          None
        } catch {
          @jmespath.JmesPathError(d) => Some((d.code, d.message))
        }
        assert_eq(
          error,
          Some(("limit_exceeded", "evaluation exceeds max_steps")),
        )
        if budget >= 2 {
          assert_eq(query.search(Json::string("kept")), Json::string("kept"))
        }
      } else {
        assert_eq(query.search(input), expected)
      }
    }
  }
  assert_work(
    "join(a,b)", "{\"a\":\"月😀\",\"b\":[\"\",\"x\"]}", 5, "\"月😀x\"",
  )
  assert_work("join(a,b)", "{\"a\":\"-\",\"b\":[]}", 3, "\"\"")
  // Keep the large value in the input only once. The expression creates
  // aliases; the first unaffordable escaping pass must fail before allocation.
  let payload = Json::object(
    Map([("payload", Json::string("\u0000".repeat(512 * 1024)))]),
  )
  let source = "map(&to_string(@),[" + Array::make(64, "@").join(",") + "])"
  let requests = Json::array([
    @json.parse("{\"expression\":\"@\",\"data\":\"before\"}"),
    Json::object(Map([("expression", Json::string(source)), ("data", payload)])),
    @json.parse("{\"expression\":\"@\",\"data\":\"after\"}"),
  ])
  guard @jmespath.search_batch(requests) is Array(replies) else {
    fail("expected isolated serialization work replies")
  }
  assert_eq(replies.length(), 3)
  assert_eq(replies[0], @json.parse("{\"ok\":true,\"result\":\"before\"}"))
  assert_eq(
    replies[1],
    @json.parse(
      "{\"ok\":false,\"error\":{\"code\":\"limit_exceeded\",\"message\":\"evaluation exceeds max_steps\",\"offset\":5}}",
    ),
  )
  assert_eq(replies[2], @json.parse("{\"ok\":true,\"result\":\"after\"}"))
}

///|
fn check_serialization() -> Unit raise {
  let value = @jmespath.parse_json_bounded(
    "{\"月😀\":\"月\\n\\\"\\\\/\",\"items\":[true,null,1]}",
  )
  for pretty in [false, true] {
    assert_eq(
      @jmespath.parse_json_bounded(@jmespath.stringify_bounded(value, pretty~)),
      value,
    )
  }
  for text in ["1.2300", "9007199254740993", "-0"] {
    guard @json.parse(text) is Number(number, ..) else {
      fail("expected numeric representation")
    }
    for pretty in [false, true] {
      assert_eq(
        @jmespath.stringify_bounded(Json::number(number, repr=text), pretty~),
        text,
      )
    }
  }
  let error = try {
    @jmespath.stringify_bounded(Json::number(1.0, repr="1,2")) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(error, Some("invalid_value"))
  let mut deep = Json::null()
  for _ in 0..<257 {
    deep = Json::array([deep])
  }
  let error = try {
    @jmespath.stringify_bounded(deep) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(error, Some("limit_exceeded"))
  assert_eq(@json.parse(@jmespath.stringify_bounded(value)), value)
}

///|
fn main raise {
  check_queries()
  check_logic()
  check_functions()
  check_string_conversion()
  check_long_conversion()
  check_number_normalization()
  check_batch()
  check_serialization()
  check_serialization_work()
  check_join_output_domain()
  check_string_affixes()
  println("REGISTRY_CONSUMER_VERSION " + @jmespath.version())
  println("REGISTRY_CONSUMER_OK")
}
