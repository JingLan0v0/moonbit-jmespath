///|
fn join_budget_data(separator : Json, items : Json) -> Json {
  Json::object(Map([("a", separator), ("b", items)]))
}

///|
fn assert_join_budget_work(
  expression : String,
  data : Json,
  required : Int32,
  expected : Json,
) -> Unit raise {
  for adjustment in [-1, 0, 1] {
    let limits = {
      ..@jmespath.default_limits(),
      max_steps: required + adjustment,
    }
    let query = @jmespath.compile(expression, limits~)
    if adjustment < 0 {
      let error = try {
        query.search(data) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.message))
      }
      assert_eq(error, Some(("limit_exceeded", "evaluation exceeds max_steps")))
    } else {
      assert_eq(query.search(data), expected)
    }
  }
}

///|
test "join charges visited elements without charging string or separator lengths" {
  let dash = Json::string("-")
  let cases = [
    (
      "join(a,b)",
      join_budget_data(dash, @json.parse("[]")),
      3,
      Json::string(""),
    ),
    (
      "join(a,b)",
      join_budget_data(dash, @json.parse("[\"x\",\"y\"]")),
      5,
      Json::string("x-y"),
    ),
    (
      "join(a,b)",
      join_budget_data(Json::string(""), @json.parse("[\"a\",\"\",\"b\"]")),
      6,
      Json::string("ab"),
    ),
    (
      "join(a,b)",
      join_budget_data(dash, @json.parse("[\"\",\"\"]")),
      5,
      Json::string("-"),
    ),
    (
      "join(a,b)",
      join_budget_data(
        Json::string("😀"),
        @json.parse("[\"月\",\"e\\u0301\",\"\"]"),
      ),
      6,
      Json::string("月😀e\u0301😀"),
    ),
    (
      "join(a,b)",
      join_budget_data(
        Json::string("\u0000"),
        Json::array([Json::string("\""), Json::string("\\"), Json::string("\n")]),
      ),
      6,
      Json::string("\"\u0000\\\u0000\n"),
    ),
    (
      "join(a,reverse(b))",
      join_budget_data(dash, @json.parse("[\"x\",\"y\"]")),
      6,
      Json::string("y-x"),
    ),
    (
      "length(join(a,b))",
      join_budget_data(Json::string("😀"), @json.parse("[\"月\",\"x\"]")),
      9,
      Json::number(3.0),
    ),
  ]
  for (source, data, required, expected) in cases {
    assert_join_budget_work(source, data, required, expected)
  }
}

///|
test "join stops at the first bad element after eager arguments and arity checks" {
  let dash = Json::string("-")
  for
    (source, data, required, code, offset) in [
      (
        "join(a,b)",
        join_budget_data(Json::number(0.0), @json.parse("[\"x\",\"y\"]")),
        3,
        "invalid_type",
        0,
      ),
      (
        "join(a,b)",
        join_budget_data(dash, Json::string("not an array")),
        3,
        "invalid_type",
        0,
      ),
      (
        "join(a,b)",
        join_budget_data(dash, @json.parse("[\"x\",0,\"later\"]")),
        5,
        "invalid_type",
        0,
      ),
      (
        "join(a,b,a)",
        join_budget_data(dash, @json.parse("[\"x\",0]")),
        4,
        "invalid_arity",
        0,
      ),
      (
        "join(a,length(b))",
        join_budget_data(dash, Json::null()),
        4,
        "invalid_type",
        7,
      ),
      (
        "not_null(a,join(a,b))",
        join_budget_data(dash, @json.parse("[\"x\",0]")),
        7,
        "invalid_type",
        11,
      ),
      ("join()", Json::null(), 1, "invalid_arity", 0),
    ] {
    for adjustment in [-1, 0, 1] {
      let budget = required + adjustment
      if budget < 1 {
        continue
      }
      let limits = { ..@jmespath.default_limits(), max_steps: budget, }
      let query = @jmespath.compile(source, limits~)
      let error = try {
        query.search(data) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.offset, d.message))
      }
      if adjustment < 0 {
        guard error is Some((actual, _, message)) else {
          fail("expected join work exhaustion")
        }
        assert_eq(actual, "limit_exceeded")
        assert_eq(message, "evaluation exceeds max_steps")
      } else {
        guard error is Some((actual, actual_offset, _)) else {
          fail("expected join diagnostic")
        }
        assert_eq((actual, actual_offset), (code, offset))
      }
    }
  }
}

///|
test "compiled join has independent work state and permits zero materialized results" {
  let limits = { ..@jmespath.default_limits(), max_steps: 5, max_results: 0, }
  let query = @jmespath.compile("join(a,b)", limits~)
  let good = join_budget_data(Json::string("-"), @json.parse("[\"x\",\"y\"]"))
  let too_many = join_budget_data(
    Json::string("-"),
    @json.parse("[\"x\",\"y\",\"z\"]"),
  )
  let bad = join_budget_data(Json::string("-"), @json.parse("[\"x\",0]"))
  assert_eq(query.search(good), Json::string("x-y"))
  for (input, expected) in [(too_many, "limit_exceeded"), (bad, "invalid_type")] {
    let error = try {
      query.search(input) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.offset))
    }
    assert_eq(error, Some((expected, 0)))
    assert_eq(query.search(good), Json::string("x-y"))
  }
  assert_eq(
    query.search(join_budget_data(Json::string("-"), @json.parse("[]"))),
    Json::string(""),
  )
  assert_eq(query.search(good), Json::string("x-y"))
}

///|
test "join batch failures preserve cached queries and successful neighbors" {
  let limits = { ..@jmespath.default_limits(), max_steps: 5, max_results: 0, }
  let good = join_budget_data(Json::string("-"), @json.parse("[\"x\",\"y\"]"))
  let inputs = [
    good,
    join_budget_data(Json::string("-"), @json.parse("[\"x\",0]")),
    join_budget_data(Json::string("-"), @json.parse("[\"x\",\"y\",\"z\"]")),
    join_budget_data(Json::string("-"), @json.parse("[]")),
    good,
  ]
  let requests = Json::array(
    inputs.map(data => {
      Json::object(
        Map([("expression", Json::string("join(a,b)")), ("data", data)]),
      )
    }),
  )
  guard @jmespath.search_batch(requests, limits~) is Array(replies) else {
    fail("expected join batch replies")
  }
  assert_eq(replies.length(), 5)
  let expected_good = @json.parse("{\"ok\":true,\"result\":\"x-y\"}")
  assert_eq(replies[0], expected_good)
  for (index, code) in [(1, "invalid_type"), (2, "limit_exceeded")] {
    assert_eq(@jmespath.search("ok", replies[index]), Json::boolean(false))
    assert_eq(
      @jmespath.search("error.code", replies[index]),
      Json::string(code),
    )
    assert_eq(
      @jmespath.search("error.offset", replies[index]),
      Json::number(0.0),
    )
  }
  assert_eq(
    @jmespath.search("error.message", replies[2]),
    Json::string("evaluation exceeds max_steps"),
  )
  assert_eq(replies[3], @json.parse("{\"ok\":true,\"result\":\"\"}"))
  assert_eq(replies[4], expected_good)
}
