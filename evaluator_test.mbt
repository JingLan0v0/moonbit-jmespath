///|
test "parentheses end projection scope before subsequent suffixes" {
  let data = @json.parse(
    "{\"a\":[{\"b\":1},{\"b\":2}],\"items\":[{\"values\":[1,2]},{\"values\":[3,4]}]}",
  )
  for
    (expression, expected) in [
      ("(a[*])[0]", "{\"b\":1}"),
      ("(a[*]).b", "null"),
      ("a[*].b", "[1,2]"),
      ("(a[*])[*].b", "[1,2]"),
      ("((a[*]))[-1].b", "2"),
      ("(a[*])[?b == `2`].b", "[2]"),
      ("(items[*].values)[0]", "[1,2]"),
      ("items[*].values[0]", "[1,3]"),
      ("(items[*].values)[0][0]", "1"),
      ("map(&(a[*])[0].b, [@])", "[1]"),
    ] {
    assert_eq(@jmespath.search(expression, data), @json.parse(expected))
  }
}

///|
test "negation respects suffix precedence and active projection tails" {
  let data = @json.parse("{\"a\":[{\"b\":1},{\"b\":2}]}")
  for
    (expression, expected) in [
      ("!a.b", "null"),
      ("!(a.b)", "true"),
      ("!a[]", "null"),
      ("!(a[])", "false"),
      ("!a[?@]", "null"),
      ("!(a[?@])", "false"),
      ("!a[0]", "false"),
      ("!a[*].b", "false"),
      ("!(a[*]).b", "null"),
      ("!a[*][]", "null"),
      ("!a[*][?b].b", "true"),
      ("!a.*", "null"),
    ] {
    assert_eq(@jmespath.search(expression, data), @json.parse(expected))
  }
}

///|
test "multi-select preserves null but evaluates other false-like inputs" {
  for expression in ["[foo,bar]", "{a:foo}", "[unknown_function()]"] {
    assert_eq(@jmespath.search(expression, Json::null()), Json::null())
  }
  for input in ["{}", "[]", "false", "0", "\"\""] {
    assert_eq(
      @jmespath.search_json("[foo,bar]", input),
      @json.parse("[null,null]"),
    )
    assert_eq(
      @jmespath.search_json("{a:foo}", input),
      @json.parse("{\"a\":null}"),
    )
  }
}

///|
test "subexpressions evaluate functions after a missing field" {
  assert_eq(
    @jmespath.search_json("missing.to_array(@)", "{}"),
    @json.parse("[null]"),
  )
  assert_eq(
    @jmespath.search_json("missing.not_null(@, 'fallback')", "{}"),
    Json::string("fallback"),
  )
  assert_eq(
    @jmespath.search_json("missing.type(@)", "{}"),
    Json::string("null"),
  )
  assert_eq(@jmespath.search_json("missing.[foo]", "{}"), Json::null())
  let error = try {
    @jmespath.search_json("missing.length(@)", "{}") |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(error, Some("invalid_type"))
}

///|
test "null multi-select projection and map keep different cardinalities" {
  let data = @json.parse("[null,{\"x\":1},{}]")
  assert_eq(@jmespath.search("[*].[x]", data), @json.parse("[[1],[null]]"))
  assert_eq(
    @jmespath.search("map(&[x], @)", data),
    @json.parse("[null,[1],[null]]"),
  )
  assert_eq(
    @jmespath.search("[*].{v:x}", data),
    @json.parse("[{\"v\":1},{\"v\":null}]"),
  )
}

///|
test "field, index, negative index, and slice evaluation" {
  let data = @json.parse(
    "{\"users\":[{\"name\":\"Ada\"},{\"name\":\"Lin\"},{\"name\":\"Sam\"}]}",
  )
  assert_eq(@jmespath.search("users[0].name", data), Json::string("Ada"))
  assert_eq(@jmespath.search("users[-1].name", data), Json::string("Sam"))
  assert_eq(
    @jmespath.search("users[0:3:2].name", data),
    @json.parse("[\"Ada\",\"Sam\"]"),
  )
}

///|
test "wildcard, flatten, filter, and pipe evaluation" {
  let data = @json.parse("{\"groups\":[[{\"v\":1},{\"v\":3}],[{\"v\":2}]]}")
  assert_eq(@jmespath.search("groups[].v", data), @json.parse("[1,3,2]"))
  assert_eq(
    @jmespath.search("groups[] | [?v >= `2`].v", data),
    @json.parse("[3,2]"),
  )
}

///|
test "boolean, comparison, fallback, and multi-select evaluation" {
  let data = @json.parse("{\"name\":\"Ada\",\"active\":true,\"score\":12}")
  assert_eq(@jmespath.search("missing || name", data), Json::string("Ada"))
  assert_eq(
    @jmespath.search("active && score >= `10`", data),
    Json::boolean(true),
  )
  assert_eq(
    @jmespath.search("{user: name, ok: score >= `10`}", data),
    @json.parse("{\"user\":\"Ada\",\"ok\":true}"),
  )
}

///|
test "compiled expressions are reusable and limits stop expansion" {
  let query = @jmespath.compile("[*]")
  assert_eq(query.search(@json.parse("[1,2]")), @json.parse("[1,2]"))
  let limits = { ..@jmespath.default_limits(), max_results: 1, }
  let stopped = try {
    @jmespath.search("[*]", @json.parse("[1,2]"), limits~) |> ignore
    false
  } catch {
    _ => true
  }
  assert_true(stopped)
}

///|
test "invalid custom limits are rejected before evaluation" {
  for
    limits in [
      { ..@jmespath.default_limits(), max_expression_chars: 0, },
      { ..@jmespath.default_limits(), max_ast_depth: 257, },
      { ..@jmespath.default_limits(), max_steps: 0, },
      { ..@jmespath.default_limits(), max_results: -1, },
    ] {
    let error = try {
      @jmespath.compile("@", limits~) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(error, Some("invalid_value"))
  }
}

///|
test "zero result and small step limits stop expansion" {
  let data = @json.parse("[1,2]")
  let result_limits = { ..@jmespath.default_limits(), max_results: 0, }
  let result_error = try {
    @jmespath.search("[*]", data, limits=result_limits) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(result_error, Some("limit_exceeded"))
  let step_limits = { ..@jmespath.default_limits(), max_steps: 1, }
  let step_error = try {
    @jmespath.search("[0]", data, limits=step_limits) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(step_error, Some("limit_exceeded"))
}

///|
test "merge keeps object budget errors ahead of later argument type errors" {
  let data = @json.parse("{\"a\":1}")
  let limits = { ..@jmespath.default_limits(), max_results: 0, }
  let error = try {
    @jmespath.search("merge(@, `1`)", data, limits~) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(error, Some("limit_exceeded"))
}

///|
test "large slice endpoints and strides are handled without overflow" {
  let data = @json.parse("[1,2,3]")
  assert_eq(@jmespath.search("[2147483647:]", data), @json.parse("[]"))
  assert_eq(@jmespath.search("[:2147483647]", data), data)
  assert_eq(@jmespath.search("[0:3:2147483647]", data), @json.parse("[1]"))
  let large = "99999999999999999999999999999999999999"
  for sign in ["", "-"] {
    assert_eq(@jmespath.search("[" + sign + large + "]", data), Json::null())
  }
  assert_eq(@jmespath.search("[-" + large + ":" + large + "]", data), data)
  assert_eq(
    @jmespath.search("[" + large + ":-" + large + ":-1]", data),
    @json.parse("[3,2,1]"),
  )
  assert_eq(@jmespath.search("[::" + large + "]", data), @json.parse("[1]"))
  assert_eq(@jmespath.search("[::-" + large + "]", data), @json.parse("[3]"))
  assert_eq(@jmespath.search("[:-1:-" + large + "]", data), @json.parse("[]"))
}

///|
test "preallocated slice projections stay independent and budgeted" {
  let items : Array[Json] = []
  for i in 0..<8 {
    items.push(Json::number(i.to_double()))
  }
  let data = Json::object(Map([("items", Json::array(items))]))
  let forward = @jmespath.compile("items[::2]")
  let first = forward.search(data)
  assert_eq(first, @json.parse("[0,2,4,6]"))
  guard first is Array(values) else { fail("expected slice array") }
  values[0] = Json::string("changed")
  values.push(Json::null())
  assert_eq(forward.search(data), @json.parse("[0,2,4,6]"))
  assert_eq(@jmespath.search("items[::-3]", data), @json.parse("[7,4,1]"))
  let limits = { ..@jmespath.default_limits(), max_results: 15, }
  let error = try {
    @jmespath.search("items[:]", data, limits~) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(error, Some("limit_exceeded"))
  let exact = { ..limits, max_results: 16, }
  assert_eq(
    @jmespath.search("items[:]", data, limits=exact),
    @json.parse("[0,1,2,3,4,5,6,7]"),
  )
}

///|
test "large slice preallocation respects the result budget" {
  let items : Array[Json] = Array(capacity=100000)
  for i in 0..<100000 {
    items.push(Json::number(i.to_double()))
  }
  let data = Json::object(Map([("items", Json::array(items))]))
  let result_count = 50000
  let need = 100000
  for expression in ["items[::2]", "items[::-2]"] {
    for budget in [0, 1, need - 1] {
      let limits = { ..@jmespath.default_limits(), max_results: budget, }
      let error = try {
        @jmespath.search(expression, data, limits~) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some(d.code)
      }
      assert_eq(error, Some("limit_exceeded"))
    }
    let exact = { ..@jmespath.default_limits(), max_results: need, }
    guard @jmespath.search(expression, data, limits=exact) is Array(result) else {
      fail("expected slice array")
    }
    assert_eq(result.length(), result_count)
    if expression == "items[::2]" {
      assert_eq(result[0], Json::number(0.0))
      assert_eq(result[result_count - 1], Json::number(99998.0))
    } else {
      assert_eq(result[0], Json::number(99999.0))
      assert_eq(result[result_count - 1], Json::number(1.0))
    }
  }
}

///|
test "array-producing functions observe the result budget" {
  let limits = { ..@jmespath.default_limits(), max_results: 1, }
  for expression in ["sort(@)", "reverse(@)", "values(@)", "keys(@)"] {
    let input = if expression == "values(@)" || expression == "keys(@)" {
      @json.parse("{\"a\":1,\"b\":2}")
    } else {
      @json.parse("[2,1]")
    }
    let error = try {
      @jmespath.search(expression, input, limits~) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(error, Some("limit_exceeded"))
  }
}

///|
test "merge duplicate fields charge one result and keep later type errors" {
  let data = @json.parse("{\"a\":1}")
  let limits = { ..@jmespath.default_limits(), max_results: 1, }
  assert_eq(@jmespath.search("merge(@, @)", data, limits~), data)
  let code = try {
    @jmespath.search("merge(@, `1`)", data, limits~) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("invalid_type"))
}

///|
test "zero result budget preserves multi-select and filter order" {
  let limits = { ..@jmespath.default_limits(), max_results: 0, }
  assert_eq(
    @jmespath.search(
      "[?@]",
      Json::array(Array::make(4, Json::boolean(false))),
      limits~,
    ),
    @json.parse("[]"),
  )
  let list_code = try {
    @jmespath.search("[unknown_function()]", Json::boolean(true), limits~)
    |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(list_code, Some("unknown_function"))
  let hash_code = try {
    @jmespath.search("{a:unknown_function()}", Json::boolean(true), limits~)
    |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(hash_code, Some("limit_exceeded"))
}

///|
test "container literal copying charges scalar items once" {
  let limits = { ..@jmespath.default_limits(), max_steps: 2, }
  for source in ["`[0,0]`", "`{\"a\":0}`"] {
    let code = try {
      @jmespath.search(source, Json::null(), limits~) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("limit_exceeded"))
  }
  assert_eq(
    @jmespath.search("`{\"a\":0}`", Json::null()),
    @json.parse("{\"a\":0}"),
  )
}

///|
test "mixed container literals charge exact steps" {
  let cases = [
    ("`[{\"a\":0},[1]]`", "[{\"a\":0},[1]]"),
    ("`{\"a\":[1],\"b\":{\"c\":0}}`", "{\"a\":[1],\"b\":{\"c\":0}}"),
  ]
  for pair in cases {
    let (source, expected) = pair
    let short = { ..@jmespath.default_limits(), max_steps: 5, }
    let code = try {
      @jmespath.search(source, Json::null(), limits=short) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("limit_exceeded"))
    let exact = { ..short, max_steps: 6, }
    assert_eq(
      @jmespath.search(source, Json::null(), limits=exact),
      @json.parse(expected),
    )
  }
}

///|
test "projections charge only collected results" {
  let empty_data = @json.parse("[{},{}]")
  let empty = { ..@jmespath.default_limits(), max_results: 0, }
  assert_eq(
    @jmespath.search("[*].missing", empty_data, limits=empty),
    @json.parse("[]"),
  )
  let data = @json.parse("[{\"value\":1},{\"value\":null},{\"value\":2}]")
  let limited = { ..@jmespath.default_limits(), max_results: 1, }
  let code = try {
    @jmespath.search("[*].value", data, limits=limited) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
  let exact = { ..limited, max_results: 2, }
  assert_eq(
    @jmespath.search("[*].value", data, limits=exact),
    @json.parse("[1,2]"),
  )
}
