///|
test "grouped projections preserve resource limits and compiled query reuse" {
  let limits = { ..@jmespath.default_limits(), max_steps: 16, }
  let query = @jmespath.compile("!(@[*])", limits~)
  let code = try {
    query.search(Json::array(Array::make(32, Json::number(1.0)))) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
  assert_eq(query.search(@json.parse("[1]")), Json::boolean(false))
  assert_eq(query.search(@json.parse("[]")), Json::boolean(true))
  let results = { ..@jmespath.default_limits(), max_results: 1, }
  let code = try {
    @jmespath.search_json("(@[*])[0]", "[1,2,3]", limits=results) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
}

///|
test "execution nesting has an explicit boundary and reusable state" {
  let allowed = "to_array(".repeat(127) + "@" + ")".repeat(127)
  assert_eq(
    @jmespath.search(allowed, Json::null()),
    Json::array([Json::null()]),
  )
  let blocked = "to_array(".repeat(128) + "@" + ")".repeat(128)
  let compiled = @jmespath.compile(blocked)
  for _ in 0..<2 {
    let code = try {
      compiled.search(Json::null()) |> ignore
      "unexpected success"
    } catch {
      @jmespath.JmesPathError(d) => d.code
    }
    assert_eq(code, "limit_exceeded")
  }
}

///|
test "JSON values supplied by library callers are depth checked iteratively" {
  let mut value = Json::null()
  for _ in 0..<256 {
    value = Json::array([value])
  }
  @jmespath.search("@", value) |> ignore
  let code = try {
    @jmespath.search("@", Json::array([value])) |> ignore
    "unexpected success"
  } catch {
    @jmespath.JmesPathError(d) => d.code
  }
  assert_eq(code, "limit_exceeded")
}

///|
test "shared output expansion is bounded before serialization or equality" {
  let expansion = "[@,@]|".repeat(29) + "[@,@]"
  for suffix in ["", "|to_string(@)", "|@ == @", "|contains([@], @)"] {
    let code = try {
      @jmespath.search(expansion + suffix, Json::number(0.0)) |> ignore
      "unexpected success"
    } catch {
      @jmespath.JmesPathError(d) => d.code
    }
    assert_eq(code, "limit_exceeded")
  }
}

///|
test "object producers charge unique keys before insertion" {
  let limits = { ..@jmespath.default_limits(), max_results: 1, }
  assert_eq(
    @jmespath.search("merge(@,@)", @json.parse("{\"a\":1}"), limits~),
    @json.parse("{\"a\":1}"),
  )
  for query in ["merge(@,@)", "{a:a,b:b}"] {
    let data = @json.parse("{\"a\":1,\"b\":2}")
    let code = try {
      @jmespath.search(query, data, limits~) |> ignore
      "unexpected success"
    } catch {
      @jmespath.JmesPathError(d) => d.code
    }
    assert_eq(code, "limit_exceeded")
  }
}

///|
test "collection reductions count work and non-finite outputs fail explicitly" {
  let limits = { ..@jmespath.default_limits(), max_steps: 3, }
  for query in ["sum(@)", "avg(@)", "contains(@, `9`)"] {
    let data = @json.parse("[1,2,3,4]")
    let code = try {
      @jmespath.search(query, data, limits~) |> ignore
      "unexpected success"
    } catch {
      @jmespath.JmesPathError(d) => d.code
    }
    assert_eq(code, "limit_exceeded")
  }
  let code = try {
    @jmespath.search_json("sum(@)", "[1e308,1e308]") |> ignore
    "unexpected success"
  } catch {
    @jmespath.JmesPathError(d) => d.code
  }
  assert_eq(code, "invalid_value")
}

///|
test "non-finite intermediate results cannot be hidden by parent expressions" {
  for
    expression in [
      "type(sum(@))", "sum(@) > `0`", "[sum(@)] | length(@)", "!sum(@)", "sum(@) || `0`",
    ] {
    let code = try {
      @jmespath.search_json(expression, "[1e308,1e308]") |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("invalid_value"))
  }
  for
    expression in [
      "type(to_number(@))", "to_number(@) == to_number(@)", "[to_number(@)] | length(@)",
    ] {
    let code = try {
      @jmespath.search(expression, Json::string("1e999")) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("invalid_value"))
  }
}

///|
test "avg charges for the additional overflow pass and still checks types" {
  let limits = { ..@jmespath.default_limits(), max_steps: 4, }
  assert_eq(
    @jmespath.search_json("avg(@)", "[1,3]", limits~),
    Json::number(2.0),
  )
  let exhausted = try {
    @jmespath.search_json("avg(@)", "[1e308,1e308]", limits~) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(exhausted, Some("limit_exceeded"))
  let mixed = try {
    @jmespath.search_json("avg(@)", "[1e308,1e308,false]") |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(mixed, Some("invalid_type"))
}

///|
test "non-finite guard respects unevaluated boolean branches" {
  let data = @json.parse("[1e308,1e308]")
  assert_eq(@jmespath.search("`true` || sum(@)", data), Json::boolean(true))
  assert_eq(@jmespath.search("`false` && sum(@)", data), Json::boolean(false))
  assert_eq(
    @jmespath.search_json("type(sum(@))", "[1e308,-1e308]"),
    Json::string("number"),
  )
}

///|
test "compiled query is reusable after intermediate overflow" {
  let query = @jmespath.compile("type(sum(@))")
  let overflowing = @json.parse("[1e308,1e308]")
  let code = try {
    query.search(overflowing) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("invalid_value"))
  assert_eq(query.search(@json.parse("[1,2]")), Json::string("number"))
}

///|
test "ordering scans and comparisons consume configured work limits" {
  let limits = { ..@jmespath.default_limits(), max_steps: 8, }
  let numbers = Json::array(Array::make(32, Json::number(1.0)))
  for
    expression in [
      "sort(@)", "min(@)", "max(@)", "sort_by(@, &@)", "min_by(@, &@)", "max_by(@, &@)",
    ] {
    let code = try {
      @jmespath.search(expression, numbers, limits~) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("limit_exceeded"))
  }
}

///|
test "long common prefixes exhaust comparison budget and query recovers" {
  let limits = { ..@jmespath.default_limits(), max_steps: 100, }
  let query = @jmespath.compile("sort(@)", limits~)
  let input = Json::array([
    Json::string("x".repeat(128) + "b"),
    Json::string("x".repeat(128) + "a"),
  ])
  let code = try {
    query.search(input) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
  assert_eq(query.search(@json.parse("[2,1]")), @json.parse("[1,2]"))
  assert_eq(
    @jmespath.search("min(@)", input),
    Json::string("x".repeat(128) + "a"),
  )
}

///|
test "bounded merge ordering is stable and does not mutate inputs" {
  let input = @json.parse(
    "[{\"k\":2,\"id\":0},{\"k\":1,\"id\":1},{\"k\":2,\"id\":2},{\"k\":1,\"id\":3},{\"k\":2,\"id\":4},{\"k\":1,\"id\":5},{\"k\":2,\"id\":6},{\"k\":1,\"id\":7}]",
  )
  assert_eq(
    @jmespath.search("sort_by(@, &k)[*].id", input),
    @json.parse("[1,3,5,7,0,2,4,6]"),
  )
  assert_eq(@jmespath.search("[*].id", input), @json.parse("[0,1,2,3,4,5,6,7]"))
  assert_eq(@jmespath.search_json("sort(@)", "[]"), @json.parse("[]"))
  assert_eq(@jmespath.search_json("sort(@)", "[1]"), @json.parse("[1]"))
}

///|
test "bounded serialization preserves compact and pretty JSON" {
  let value = @json.parse(
    "{\"text\":\"月\\n\\\"\\\\/\",\"items\":[true,null,1]}",
  )
  for pretty in [true, false] {
    assert_eq(@json.parse(@jmespath.stringify_bounded(value, pretty~)), value)
  }
}

///|
test "batch envelopes are counted before accepting a deep result" {
  let mut data = Json::null()
  for _ in 0..<255 {
    data = Json::array([data])
  }
  let requests = Json::array([
    Json::object(Map([("expression", Json::string("@")), ("data", data)])),
    @json.parse("{\"expression\":\"@\",\"data\":42}"),
  ])
  let result = @jmespath.search_batch(requests)
  @jmespath.stringify_bounded(result, pretty=true) |> ignore
  assert_eq(
    @jmespath.search("[0].error.code", result),
    Json::string("limit_exceeded"),
  )
  assert_eq(@jmespath.search("[1].result", result), Json::number(42.0))
}

///|
test "iterative equality compares object members independent of order" {
  assert_eq(
    @jmespath.search_json(
      "a == b", "{\"a\":{\"x\":[1,null],\"y\":true},\"b\":{\"y\":true,\"x\":[1,null]}}",
    ),
    Json::boolean(true),
  )
  assert_eq(
    @jmespath.search_json("a == b", "{\"a\":{\"x\":[1]},\"b\":{\"x\":[2]}}"),
    Json::boolean(false),
  )
  assert_eq(
    @jmespath.search_json("a != b", "{\"a\":[1,2],\"b\":[2,1]}"),
    Json::boolean(true),
  )
}

///|
test "string length and reversal consume work and recover" {
  let limits = { ..@jmespath.default_limits(), max_steps: 16, }
  for expression in ["length(@)", "reverse(@)"] {
    let query = @jmespath.compile(expression, limits~)
    let code = try {
      query.search(Json::string("x".repeat(128))) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("limit_exceeded"))
    assert_eq(
      query.search(Json::string("")),
      if expression == "length(@)" {
        Json::number(0.0)
      } else {
        Json::string("")
      },
    )
  }
}

///|
test "string operations preserve Unicode scalars and array semantics" {
  for text in ["", "a", "a😀月", "e\u0301", "\u{10000}\u{10ffff}"] {
    let input = Json::string(text)
    assert_eq(
      @jmespath.search("length(@)", input),
      Json::number(text.iter().count().to_double()),
    )
    assert_eq(@jmespath.search("reverse(reverse(@))", input), input)
  }
  assert_eq(
    @jmespath.search_json("reverse(@)", "[1,null,2]"),
    @json.parse("[2,null,1]"),
  )
  assert_eq(@jmespath.search_json("length(@)", "{\"a\":1}"), Json::number(1.0))
}

///|
test "compound expression references retain resource limits and query reuse" {
  let limits = { ..@jmespath.default_limits(), max_steps: 16, }
  let query = @jmespath.compile("map(&@ || `0`, @)", limits~)
  let code = try {
    query.search(Json::array(Array::make(32, Json::null()))) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
  assert_eq(query.search(Json::array([Json::null()])), @json.parse("[0]"))
}

///|
test "bounded serialization rejects forged numeric representations" {
  for
    repr in [
      "null", "true", "[]", "1,2", "01", "1e999", "2", "", "+1", "1.", "1e", " 1",
      "1\n", "1\t2", "１", "1😀", "\u00001", "0x1",
    ] {
    let forged = Json::number(1.0, repr~)
    let code = try {
      @jmespath.stringify_bounded(forged) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("invalid_value"))
  }
}

///|
test "numeric representation validation preserves matching precision and notation" {
  for
    text in [
      "9007199254740993", "10000000000000000000", "1.2300", "1e-30", "-0", "1E+2",
      "-0.000e-10",
    ] {
    let parsed = @json.parse(text)
    guard parsed is Number(number, ..) else { fail("expected number") }
    let value = Json::number(number, repr=text)
    for pretty in [true, false] {
      assert_eq(@jmespath.stringify_bounded(value, pretty~), text)
    }
    assert_eq(@jmespath.search("@", value), parsed)
  }
}

///|
test "round-trip representations keep integer and decimal syntax and numeric identity" {
  for
    text in [
      "0", "-0", "1", "0.125", "1.2300", "999999999", "-999999999", "1000000000",
      "1e3", "-2147483648", "2147483647", "2147483648",
    ] {
    guard @json.parse(text) is Number(n, ..) else { fail("number") }
    let good = Json::number(n, repr=text)
    assert_eq(@jmespath.stringify_bounded(good), text)
    let bad = Json::number(n + 1.0, repr=text)
    let error = try {
      @jmespath.search("@", bad) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.message)
    }
    assert_eq(error, Some("numeric representation disagrees with value"))
  }
  for text in ["00", "-00", "+0", "-", "-0x", "٠"] {
    let bad = Json::number(0.0, repr=text)
    let code = try {
      @jmespath.stringify_bounded(bad) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("invalid_value"))
  }
}

///|
test "raw numeric arrays still validate boundary and exceptional elements" {
  let items = Array::make(32, Json::number(1.0))
  let query = @jmespath.compile("length(@)")
  let data = Json::array(items)
  for index in [0, 1, 7, 8, 31] {
    for bad in [Json::number(1.0, repr="2"), Json::number(1.0e308 * 10.0)] {
      items[index] = bad
      let code = try {
        query.search(data) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some(d.code)
      }
      assert_eq(code, Some("invalid_value"))
      items[index] = Json::number(1.0)
    }
  }
  let width = (16777216 - 2) / 33
  let numbers = Array::make(width, Json::number(0.0))
  assert_eq(query.search(Json::array(numbers)), Json::number(width.to_double()))
  numbers.push(Json::number(0.0))
  let message = try {
    query.search(Json::array(numbers)) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.message)
  }
  assert_eq(message, Some("JSON output estimate exceeds 16 Mi UTF-16 units"))
}

///|
test "forged numeric representations are isolated before evaluation" {
  let forged = Json::object(Map([("n", Json::number(1.0, repr="1,2"))]))
  let query = @jmespath.compile("type(n)")
  let code = try {
    query.search(forged) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("invalid_value"))
  assert_eq(query.search(@json.parse("{\"n\":1}")), Json::string("number"))
  let requests = Json::array([
    Json::object(
      Map([("expression", Json::string("@")), ("data", Json::string("before"))]),
    ),
    Json::object(
      Map([("expression", Json::string("to_string(@)")), ("data", forged)]),
    ),
    Json::object(
      Map([("expression", Json::string("@")), ("data", Json::string("after"))]),
    ),
  ])
  let replies = @jmespath.search_batch(requests)
  assert_eq(@jmespath.search("[0].result", replies), Json::string("before"))
  assert_eq(
    @jmespath.search("[1].error.code", replies),
    Json::string("invalid_value"),
  )
  assert_eq(@jmespath.search("[2].result", replies), Json::string("after"))
  @jmespath.stringify_bounded(replies) |> ignore
}
