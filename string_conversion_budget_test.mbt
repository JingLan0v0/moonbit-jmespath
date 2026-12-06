///|
fn assert_string_conversion_work(
  source : String,
  text : String,
  required : Int32,
  expected : String,
) -> Unit raise {
  let input = @json.parse(text)
  let result = @json.parse(expected)
  for budget in [required - 1, required, required + 1] {
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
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
      assert_eq(query.search(input), result)
    }
  }
}

///|
test "reverse preserves Unicode scalars with UTF16 fees and array materialization" {
  // Reverse precharges UTF-16 units; length then counts Unicode scalars.
  // The combining mark is a scalar of its own, rather than a grapheme cluster.
  for
    (source, text, required, expected) in [
      ("reverse(a)", "{\"a\":\"\",\"b\":null}", 2, "\"\""),
      ("reverse(a)", "{\"a\":\"abc\",\"b\":null}", 5, "\"cba\""),
      ("reverse(a)", "{\"a\":\"😀\",\"b\":null}", 4, "\"😀\""),
      (
        "reverse(a)", "{\"a\":\"月😀e\\u0301\",\"b\":null}", 7, "\"\\u0301e😀月\"",
      ),
      (
        "reverse(reverse(a))", "{\"a\":\"月😀e\\u0301\",\"b\":null}", 13, "\"月😀e\\u0301\"",
      ),
      ("length(reverse(a))", "{\"a\":\"月😀e\\u0301\",\"b\":null}", 12, "4"),
      ("type(reverse(a))", "{\"a\":\"😀\",\"b\":null}", 5, "\"string\""),
      (
        "a | reverse(@)", "{\"a\":\"月😀\",\"b\":\"wrong\"}", 7, "\"😀月\"",
      ),
      (
        "contains(reverse(a),b)", "{\"a\":\"月😀e\",\"b\":\"😀月\"}", 8, "true",
      ),
      ("not_null(a,reverse(b))", "{\"a\":0,\"b\":\"😀\"}", 6, "0"),
      (
        "reverse(a)", "{\"a\":[0,null,{\"x\":1}],\"b\":null}", 2, "[{\"x\":1},null,0]",
      ),
      ("length(reverse(a))", "{\"a\":[0,null,{\"x\":1}],\"b\":null}", 3, "3"),
    ] {
    assert_string_conversion_work(source, text, required, expected)
  }
  let data = @json.parse("{\"a\":[0,null,2],\"b\":null}")
  for results in [5, 6, 7] {
    let limits = {
      ..@jmespath.default_limits(),
      max_steps: 3,
      max_results: results,
    }
    let query = @jmespath.compile("reverse(reverse(a))", limits~)
    if results < 6 {
      let error = try {
        query.search(data) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.message))
      }
      assert_eq(
        error,
        Some(("limit_exceeded", "evaluation exceeds max_results")),
      )
      assert_eq(
        query.search(@json.parse("{\"a\":[],\"b\":null}")),
        @json.parse("[]"),
      )
    } else {
      assert_eq(query.search(data), @json.parse("[0,null,2]"))
    }
  }
}

///|
test "number conversion charges its inclusive whitelist prefix before strict parsing" {
  // The first forbidden scalar is charged and prevents parsing the remaining
  // suffix; strings containing only allowed characters still need JSON grammar.
  for
    (source, text, required, expected) in [
      ("to_number(a)", "{\"a\":0,\"b\":null}", 2, "0"),
      ("to_number(a)", "{\"a\":-0,\"b\":null}", 2, "0"),
      ("to_number(a)", "{\"a\":[],\"b\":null}", 2, "null"),
      ("to_number(a)", "{\"a\":[1],\"b\":null}", 2, "null"),
      ("to_number(a)", "{\"a\":{},\"b\":null}", 2, "null"),
      ("to_number(a)", "{\"a\":false,\"b\":null}", 2, "null"),
      ("to_number(a)", "{\"a\":null,\"b\":null}", 2, "null"),
      ("to_number(a)", "{\"a\":\"\",\"b\":null}", 2, "null"),
      ("to_number(a)", "{\"a\":\"0\",\"b\":null}", 3, "0"),
      ("to_number(a)", "{\"a\":\"-1.25e-2\",\"b\":null}", 10, "-0.0125"),
      ("to_number(a)", "{\"a\":\"1e+2\",\"b\":null}", 6, "100"),
      ("to_number(a)", "{\"a\":\" 125\\r\\n\\t\",\"b\":null}", 9, "125"),
      ("to_number(a)", "{\"a\":\"01\",\"b\":null}", 4, "null"),
      ("to_number(a)", "{\"a\":\"+1\",\"b\":null}", 4, "null"),
      ("to_number(a)", "{\"a\":\".5\",\"b\":null}", 4, "null"),
      ("to_number(a)", "{\"a\":\"1.\",\"b\":null}", 4, "null"),
      ("to_number(a)", "{\"a\":\"1e+\",\"b\":null}", 5, "null"),
      ("to_number(a)", "{\"a\":\"1 2\",\"b\":null}", 5, "null"),
      ("to_number(a)", "{\"a\":\"0x10\",\"b\":null}", 4, "null"),
      ("to_number(a)", "{\"a\":\"12x99999\",\"b\":null}", 5, "null"),
      ("to_number(a)", "{\"a\":\"[1,2]\",\"b\":null}", 3, "null"),
      ("to_number(a)", "{\"a\":\"1😀9999\",\"b\":null}", 4, "null"),
      ("to_number(a)", "{\"a\":\"１\",\"b\":null}", 3, "null"),
      ("to_number(a)", "{\"a\":\"\\u00a012\",\"b\":null}", 3, "null"),
      ("to_number(a)", "{\"a\":\"\\u00001\",\"b\":null}", 3, "null"),
      ("to_number(reverse(a))", "{\"a\":\"21\",\"b\":null}", 7, "12"),
      ("to_number(reverse(a))", "{\"a\":\"12😀\",\"b\":null}", 8, "null"),
      ("to_number(reverse(a))", "{\"a\":\"😀21\",\"b\":null}", 10, "null"),
      ("type(to_number(a))", "{\"a\":[],\"b\":null}", 3, "\"null\""),
      ("not_null(to_number(a),b)", "{\"a\":\"12x999\",\"b\":[0]}", 7, "[0]"),
      ("a | to_number(@)", "{\"a\":\"12\",\"b\":\"wrong\"}", 6, "12"),
      ("a || to_number()", "{\"a\":0,\"b\":null}", 2, "0"),
    ] {
    assert_string_conversion_work(source, text, required, expected)
  }
}

///|
test "conversion failures keep priority representation and reusable query isolation" {
  for
    (source, text, budget, code, offset) in [
      ("length(reverse(a))", "{\"a\":0,\"b\":null}", 2, "limit_exceeded", 7),
      ("length(reverse(a))", "{\"a\":0,\"b\":null}", 3, "invalid_type", 7),
      ("to_number(reverse(a))", "{\"a\":0,\"b\":null}", 2, "limit_exceeded", 10),
      ("to_number(reverse(a))", "{\"a\":0,\"b\":null}", 3, "invalid_type", 10),
      (
        "reverse(to_number(a))", "{\"a\":\"12\",\"b\":null}", 4, "limit_exceeded",
        8,
      ),
      (
        "reverse(to_number(a))", "{\"a\":\"12\",\"b\":null}", 5, "invalid_type",
        0,
      ),
      (
        "type(to_number(a))", "{\"a\":\"1e999\",\"b\":null}", 7, "limit_exceeded",
        5,
      ),
      (
        "type(to_number(a))", "{\"a\":\"1e999\",\"b\":null}", 8, "invalid_value",
        0,
      ),
      (
        "length(to_number(a))", "{\"a\":\"1e999\",\"b\":null}", 8, "invalid_value",
        0,
      ),
      (
        "not_null(a,to_number(b))", "{\"a\":0,\"b\":\"1e999\"}", 9, "invalid_value",
        0,
      ),
      (
        "to_number(a,reverse(b))", "{\"a\":\"12\",\"b\":0}", 3, "limit_exceeded",
        12,
      ),
      (
        "to_number(a,reverse(b))", "{\"a\":\"12\",\"b\":0}", 4, "invalid_type", 12,
      ),
      ("to_number()", "{\"a\":null,\"b\":null}", 1, "invalid_arity", 0),
      ("reverse()", "{\"a\":null,\"b\":null}", 1, "invalid_arity", 0),
    ] {
    let input = @json.parse(text)
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
    let query = @jmespath.compile(source, limits~)
    let error = try {
      query.search(input) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.offset))
    }
    assert_eq(error, Some((code, offset)))
  }
  // String conversion returns a binary64 value, without preserving spelling.
  // A supplied numeric repr has a separate passthrough guarantee.
  for text in ["-0", " -0 ", "-0.0", "-1e-999"] {
    let input = Json::object(
      Map([("a", Json::string(text)), ("b", Json::null())]),
    )
    let converted = @jmespath.search("to_number(a)", input)
    assert_eq(converted, Json::number(0.0))
    assert_eq(@jmespath.stringify_bounded(converted), "0")
  }
  let repr_limits = { ..@jmespath.default_limits(), max_steps: 2, }
  let passthrough = @jmespath.compile("to_number(a)", limits=repr_limits)
  for repr in ["-0", "-0.0", "-1e-999"] {
    let number = Json::number(0.0, repr~)
    let input = Json::object(Map([("a", number), ("b", Json::null())]))
    assert_eq(@jmespath.stringify_bounded(passthrough.search(input)), repr)
  }
  let source = "type(to_number(a))"
  let limits = { ..@jmespath.default_limits(), max_steps: 8, }
  let query = @jmespath.compile(source, limits~)
  let overflow = @json.parse("{\"a\":\"1e999\",\"b\":null}")
  let exhausted = @json.parse("{\"a\":\"123456\",\"b\":null}")
  let valid = @json.parse("{\"a\":\"12\",\"b\":null}")
  for
    (input, code) in [
      (overflow, "invalid_value"),
      (exhausted, "limit_exceeded"),
    ] {
    let error = try {
      query.search(input) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(error, Some(code))
    assert_eq(query.search(valid), Json::string("number"))
  }
  let requests = Json::array([
    @json.parse("{\"expression\":\"@\",\"data\":\"before\"}"),
    Json::object(
      Map([("expression", Json::string(source)), ("data", overflow)]),
    ),
    Json::object(Map([("expression", Json::string(source)), ("data", valid)])),
    Json::object(
      Map([("expression", Json::string(source)), ("data", exhausted)]),
    ),
    @json.parse(
      "{\"expression\":\"to_number(a)\",\"data\":{\"a\":\"-0\",\"b\":null}}",
    ),
    Json::object(Map([("expression", Json::string(source)), ("data", valid)])),
    @json.parse("{\"expression\":\"@\",\"data\":\"after\"}"),
  ])
  guard @jmespath.search_batch(requests, limits~) is Array(replies) else {
    fail("expected isolated conversion batch replies")
  }
  assert_eq(replies.length(), 7)
  assert_eq(replies[0], @json.parse("{\"ok\":true,\"result\":\"before\"}"))
  assert_eq(
    @jmespath.search("error.code", replies[1]),
    Json::string("invalid_value"),
  )
  assert_eq(replies[2], @json.parse("{\"ok\":true,\"result\":\"number\"}"))
  assert_eq(
    @jmespath.search("error.code", replies[3]),
    Json::string("limit_exceeded"),
  )
  assert_eq(
    @jmespath.stringify_bounded(@jmespath.search("result", replies[4])),
    "0",
  )
  assert_eq(replies[5], replies[2])
  assert_eq(replies[6], @json.parse("{\"ok\":true,\"result\":\"after\"}"))
}

///|
test "long exponent cancellation cannot conceal overflow or poison later queries" {
  let first = "0." + "0".repeat(65227) + "1e655360"
  let second = "0." + "0".repeat(65520) + "1e6553600000"
  assert_eq(first.length(), 65237)
  assert_eq(second.length(), 65534)
  // Decimal-point displacement cannot cancel these much larger exponents.
  // At the exact threshold all syntax has been scanned before overflow is raised.
  for text in [first, second, "-" + first, "-" + second] {
    let input = Json::object(
      Map([("a", Json::string(text)), ("b", Json::number(0.0))]),
    )
    for
      (source, nodes) in [
        ("to_number(a)", 2),
        ("type(to_number(a))", 3),
        ("not_null(b,to_number(a))", 4),
      ] {
      let required = text.length() + nodes
      for adjustment in [-1, 0, 1] {
        let limits = {
          ..@jmespath.default_limits(),
          max_steps: required + adjustment,
        }
        let query = @jmespath.compile(source, limits~)
        let error = try {
          query.search(input) |> ignore
          None
        } catch {
          @jmespath.JmesPathError(d) => Some(d.code)
        }
        assert_eq(
          error,
          Some(if adjustment < 0 { "limit_exceeded" } else { "invalid_value" }),
        )
        let valid = @json.parse("{\"a\":\"1\",\"b\":null}")
        assert_eq(
          query.search(valid),
          if source == "type(to_number(a))" {
            Json::string("number")
          } else {
            Json::number(1.0)
          },
        )
      }
    }
  }
  let limits = { ..@jmespath.default_limits(), max_steps: first.length() + 2, }
  let requests = Json::array([
    @json.parse("{\"expression\":\"@\",\"data\":\"before\"}"),
    Json::object(
      Map([
        ("expression", Json::string("to_number(a)")),
        ("data", Json::object(Map([("a", Json::string(first))]))),
      ]),
    ),
    @json.parse("{\"expression\":\"to_number(a)\",\"data\":{\"a\":\"1\"}}"),
    @json.parse("{\"expression\":\"@\",\"data\":\"after\"}"),
  ])
  guard @jmespath.search_batch(requests, limits~) is Array(replies) else {
    fail("expected isolated long conversion batch replies")
  }
  assert_eq(replies[0], @json.parse("{\"ok\":true,\"result\":\"before\"}"))
  assert_eq(
    @jmespath.search("error.code", replies[1]),
    Json::string("invalid_value"),
  )
  assert_eq(replies[2], @json.parse("{\"ok\":true,\"result\":1}"))
  assert_eq(replies[3], @json.parse("{\"ok\":true,\"result\":\"after\"}"))
}

///|
test "long finite conversions retain grammar priority underflow and rounding boundaries" {
  let zeros = "0".repeat(65227)
  let prefix = "0." + zeros
  for
    (text, expected) in [
      (prefix + "1e65228", "1"),
      ("1" + zeros + "e-65227", "1"),
      ("1." + zeros + "e0", "1"),
      (prefix + "0e6553600000", "0"),
      ("-" + prefix + "0e6553600000", "0"),
      (prefix + "1e-6553600000", "0"),
      ("-" + prefix + "1e-6553600000", "0"),
      (prefix + "17976931348623157e65536", "1.7976931348623157e308"),
      (prefix + "17976931348623158e65536", "1.7976931348623157e308"),
      (prefix + "5e64904", "5e-324"),
      (prefix + "24703282292062327e64904", "0"),
      (prefix + "24703282292062328e64904", "5e-324"),
      (prefix + "10000000000000001e65228", "1"),
      (prefix + "10000000000000003e65228", "1.0000000000000002"),
    ] {
    assert_string_conversion_work(
      "to_number(a)",
      "{\"a\":\"" + text + "\",\"b\":null}",
      text.length() + 2,
      expected,
    )
  }
  let overflows = [
    prefix + "1e655360",
    "0." + "0".repeat(65520) + "1e6553600000",
  ]
  for base in overflows {
    // The first rejected character decides null before any numeric conversion;
    // an all-whitelisted but malformed second exponent also decides null.
    for
      (text, scanned) in [
        (base + "x" + "9".repeat(32), base.length() + 1),
        (base + "e0", base.length() + 2),
        (base + "+", base.length() + 1),
        ("+" + base, base.length() + 1),
      ] {
      assert_string_conversion_work(
        "to_number(a)",
        "{\"a\":\"" + text + "\",\"b\":null}",
        scanned + 2,
        "null",
      )
    }
  }
  let beyond_max = prefix + "17976931348623159e65536"
  for
    budget in [
      beyond_max.length() + 1,
      beyond_max.length() + 2,
      beyond_max.length() + 3,
    ] {
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
    let input = Json::object(Map([("a", Json::string(beyond_max))]))
    let query = @jmespath.compile("to_number(a)", limits~)
    let error = try {
      query.search(input) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(
      error,
      Some(
        if budget < beyond_max.length() + 2 {
          "limit_exceeded"
        } else {
          "invalid_value"
        },
      ),
    )
  }
}
