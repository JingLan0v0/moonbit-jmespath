///|
test "materialized result budgets include intermediates and unique object fields" {
  let cases = [
    ("{a:first,a:second}", "{\"first\":1,\"second\":2}", 1, "{\"a\":2}"),
    ("{a:[first],a:[second]}", "{\"first\":1,\"second\":2}", 3, "{\"a\":[2]}"),
    (
      "merge(left,right)", "{\"left\":{\"a\":1},\"right\":{\"a\":2,\"b\":3}}", 2,
      "{\"a\":2,\"b\":3}",
    ),
    (
      "merge({a:first},{a:second})", "{\"first\":1,\"second\":2}", 3, "{\"a\":2}",
    ),
    ("map(&missing,@)", "[{},{}]", 2, "[null,null]"),
    ("[?keep].missing", "[{\"keep\":true},{\"keep\":true}]", 2, "[]"),
    ("[*].{a:@}", "[1,2]", 4, "[{\"a\":1},{\"a\":2}]"),
    ("`[1,2]` | [@,@]", "null", 2, "[[1,2],[1,2]]"),
    ("map(&`[1,2]`,@)", "[0,0,0]", 3, "[[1,2],[1,2],[1,2]]"),
    ("map(&[@],@)", "[0,0,0]", 6, "[[0],[0],[0]]"),
    ("reverse(@)[0]", "[1,2,3]", 3, "3"),
    ("[::2] | length(@)", "[1,2,3,4]", 4, "2"),
    (
      "[?keep]", "[{\"keep\":true},{\"keep\":true}]", 4, "[{\"keep\":true},{\"keep\":true}]",
    ),
    ("[]", "[[1],[2]]", 4, "[1,2]"),
    ("*", "{\"a\":1,\"b\":2}", 4, "[1,2]"),
  ]
  for (source, input, required, expected) in cases {
    let data = @json.parse(input)
    let result = @json.parse(expected)
    for budget in [required, required + 1] {
      let limits = { ..@jmespath.default_limits(), max_results: budget, }
      let query = @jmespath.compile(source, limits~)
      assert_eq(query.search(data), result)
    }
    let limits = { ..@jmespath.default_limits(), max_results: required - 1, }
    let query = @jmespath.compile(source, limits~)
    let error = try {
      query.search(data) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.message))
    }
    assert_eq(error, Some(("limit_exceeded", "evaluation exceeds max_results")))
  }
}

///|
test "zero result budget permits references literals and empty projections" {
  let limits = { ..@jmespath.default_limits(), max_results: 0, }
  for
    (source, input, expected) in [
      ("[*].missing", "[{},{}]", "[]"),
      ("[?missing]", "[{},{}]", "[]"),
      ("map(&[@],@)", "[]", "[]"),
      ("to_array(@)", "[1,2]", "[1,2]"),
      ("`[1,2]`", "null", "[1,2]"),
      ("{a:missing}", "null", "null"),
      ("[@,@]", "null", "null"),
      ("missing || `[1,2]`", "{}", "[1,2]"),
    ] {
    assert_eq(
      @jmespath.search_json(source, input, limits~),
      @json.parse(expected),
    )
  }
}

///|
test "result budget errors preserve literal isolation across query and batch reuse" {
  let source = "map(&`[0,1]`,@)"
  let limits = { ..@jmespath.default_limits(), max_results: 2, }
  let query = @jmespath.compile(source, limits~)
  let too_many = @json.parse("[0,0,0]")
  let one = @json.parse("[0]")
  let error = try {
    query.search(too_many) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some((d.code, d.message))
  }
  assert_eq(error, Some(("limit_exceeded", "evaluation exceeds max_results")))
  guard query.search(one) is Array(results) && results[0] is Array(literal) else {
    fail("expected copied container literal")
  }
  literal.push(Json::number(9.0))
  assert_eq(query.search(one), @json.parse("[[0,1]]"))
  let requests = Json::array(
    [too_many, one, @json.parse("[0,0]")].map(data => {
      Json::object(Map([("expression", Json::string(source)), ("data", data)]))
    }),
  )
  guard @jmespath.search_batch(requests, limits~) is Array(replies) else {
    fail("expected batch responses")
  }
  assert_eq(
    @jmespath.search("error.code", replies[0]),
    Json::string("limit_exceeded"),
  )
  assert_eq(@jmespath.search("result", replies[1]), @json.parse("[[0,1]]"))
  assert_eq(
    @jmespath.search("result", replies[2]),
    @json.parse("[[0,1],[0,1]]"),
  )
  guard @jmespath.search("result", replies[1]) is Array(first) &&
    first[0] is Array(first_literal) else {
    fail("expected first successful literal")
  }
  first_literal.push(Json::number(7.0))
  assert_eq(
    @jmespath.search("result", replies[2]),
    @json.parse("[[0,1],[0,1]]"),
  )
}

///|
test "map preserves reference errors before result-budget exhaustion" {
  let data = @json.parse("[1,2]")
  for budget in [0, 1] {
    let limits = { ..@jmespath.default_limits(), max_results: budget, }
    for
      (source, expected_code) in [
        ("map(&length(@),@)", "invalid_type"),
        ("map(&length(),@)", "invalid_arity"),
        ("map(&missing_function(),@)", "unknown_function"),
      ] {
      let query = @jmespath.compile(source, limits~)
      let diagnostic = try {
        query.search(data) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.offset))
      }
      assert_eq(diagnostic, Some((expected_code, 5)))
      assert_eq(query.search(@json.parse("[]")), @json.parse("[]"))
    }
  }
}

///|
test "multi-hash preallocation respects result and step budgets" {
  let source = "{a:a,b:b,c:c,d:d,e:e,f:f,g:g,h:h}"
  let data = @json.parse(
    "{\"a\":0,\"b\":1,\"c\":2,\"d\":3,\"e\":4,\"f\":5,\"g\":6,\"h\":7}",
  )
  let expected = @json.parse(
    "{\"a\":0,\"b\":1,\"c\":2,\"d\":3,\"e\":4,\"f\":5,\"g\":6,\"h\":7}",
  )
  let exact_results = { ..@jmespath.default_limits(), max_results: 8, }
  assert_eq(@jmespath.search(source, data, limits=exact_results), expected)
  let short_results = { ..@jmespath.default_limits(), max_results: 7, }
  let result_error = try {
    @jmespath.search(source, data, limits=short_results) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some((d.code, d.message))
  }
  assert_eq(
    result_error,
    Some(("limit_exceeded", "evaluation exceeds max_results")),
  )
  let exact_steps = { ..@jmespath.default_limits(), max_steps: 9, }
  assert_eq(@jmespath.search(source, data, limits=exact_steps), expected)
  let short_steps = { ..@jmespath.default_limits(), max_steps: 8, }
  let step_error = try {
    @jmespath.search(source, data, limits=short_steps) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some((d.code, d.message))
  }
  assert_eq(
    step_error,
    Some(("limit_exceeded", "evaluation exceeds max_steps")),
  )
}
