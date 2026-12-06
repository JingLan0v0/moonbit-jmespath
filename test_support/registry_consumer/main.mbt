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
  check_batch()
  check_serialization()
  println("REGISTRY_CONSUMER_VERSION " + @jmespath.version())
  println("REGISTRY_CONSUMER_OK")
}
