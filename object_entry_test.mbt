///|
test "object entry traversal preserves empty values and later siblings" {
  let cases = [
    ("{\"a\":{},\"b\":{}}", 4, true),
    ("{\"a\":[{},1],\"b\":[{},2]}", 6, false),
    ("{\"a\":{\"x\":{},\"y\":1},\"b\":{\"y\":2,\"x\":{}}}", 8, false),
    ("{\"a\":[{},[],{\"x\":{}},1],\"b\":[{},[],{\"x\":{}},1]}", 10, true),
    ("{\"a\":{},\"b\":{\"x\":{}}}", 4, false),
    (
      "{\"a\":{\"月😀\":{},\"later\":9},\"b\":{\"x\":{},\"later\":9}}", 7, false,
    ),
    ("{\"a\":{\"x\":{},\"later\":9},\"b\":{\"x\":[],\"later\":9}}", 6, false),
  ]
  for (text, required, expected) in cases {
    assert_singleton_work("a == b", @json.parse(text), required, expected)
  }
}

///|
test "shared empty objects are charged per occurrence and recover after mutation" {
  let empty : Map[String, Json] = Map([])
  let shared = Json::array([Json::object(empty), Json::object(empty)])
  let data = Json::object(Map([("a", shared), ("b", shared)]))
  assert_singleton_work("a == b", data, 6, true)
  let limits = { ..@jmespath.default_limits(), max_steps: 6, }
  let query = @jmespath.compile("a == b", limits~)
  empty["x"] = Json::number(1.0)
  assert_singleton_work("a == b", data, 10, true)
  let code = try {
    query.search(data) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
  empty.clear()
  assert_eq(query.search(data), Json::boolean(true))
}

///|
test "membership resumes after empty children and restores state after exhaustion" {
  let empty : Map[String, Json] = Map([])
  let target = Json::object(
    Map([("x", Json::object(empty)), ("y", Json::number(9.0))]),
  )
  let miss = Json::object(
    Map([("x", Json::number(0.0)), ("y", Json::number(9.0))]),
  )
  let data = Json::object(
    Map([("a", Json::array([miss, target])), ("b", target)]),
  )
  assert_singleton_work("contains(a,b)", data, 13, true)
  let limits = { ..@jmespath.default_limits(), max_steps: 13, }
  let query = @jmespath.compile("contains(a,b)", limits~)
  empty["k"] = Json::number(0.0)
  assert_singleton_work("contains(a,b)", data, 15, true)
  let code = try {
    query.search(data) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
  empty.clear()
  assert_eq(query.search(data), Json::boolean(true))
}
