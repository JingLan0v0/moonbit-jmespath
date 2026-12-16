///|
fn single_member_test_value(key : String, value : Json, depth : Int32) -> Json {
  let mut current = value
  for _ in 0..<depth {
    current = Json::object(Map([(key, current)]))
  }
  current
}

///|
test "single member objects preserve Unicode charges and ancestor siblings" {
  for key in ["x", "月😀", ""] {
    for depth in [0, 1, 64, 254] {
      let value = single_member_test_value(key, Json::number(1.0), depth)
      let work = (key.length() + 1) * depth
      let pair = Json::object(Map([("a", value), ("b", value)]))
      assert_singleton_work("a == b", pair, work + 4, true)
      let left = Json::array([value, Json::number(2.0)])
      let right = Json::array([value, Json::number(3.0)])
      assert_singleton_work(
        "a == b",
        Json::object(Map([("a", left), ("b", right)])),
        work + 6,
        false,
      )
      let left = Json::object(Map([("x", value), ("y", Json::number(2.0))]))
      let right = Json::object(Map([("x", value), ("y", Json::number(3.0))]))
      assert_singleton_work(
        "a == b",
        Json::object(Map([("a", left), ("b", right)])),
        work + 8,
        false,
      )
    }
  }
}

///|
test "single member missing keys charge the left key before lookup" {
  for key in ["", "月😀", "__proto__", "constructor", "k".repeat(10000)] {
    let value = Json::object(Map([(key, Json::null())]))
    let same = Json::object(Map([("a", value), ("b", value)]))
    assert_singleton_work("a == b", same, key.length() + 5, true)
    let other = Json::object(Map([("other", Json::null())]))
    let missing = Json::object(Map([("a", value), ("b", other)]))
    assert_singleton_work("a == b", missing, key.length() + 4, false)
  }
  let left = Json::object(Map([("x", Json::null())]))
  let right = Json::object(Map([("月😀", Json::null())]))
  assert_singleton_work(
    "a == b",
    Json::object(Map([("a", left), ("b", right)])),
    5,
    false,
  )
  assert_singleton_work(
    "a == b",
    Json::object(Map([("a", right), ("b", left)])),
    7,
    false,
  )
}

///|
test "shared single member object children remain charged and recover" {
  let leaf : Map[String, Json] = Map([("x", Json::number(1.0))])
  let value = single_member_test_value("x", Json::object(leaf), 63)
  let shared = Json::array([value, value])
  let data = Json::object(Map([("a", shared), ("b", shared)]))
  assert_singleton_work("a == b", data, 262, true)
  let limits = { ..@jmespath.default_limits(), max_steps: 262, }
  let query = @jmespath.compile("a == b", limits~)
  leaf["x"] = Json::array([Json::number(1.0)])
  let code = try {
    query.search(data) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
  leaf["x"] = Json::number(1.0)
  assert_eq(query.search(data), Json::boolean(true))
}

///|
test "single member object depth preflight takes priority and recovers" {
  let value = single_member_test_value("月😀", Json::number(1.0), 255)
  let data = Json::object(Map([("a", value), ("b", value)]))
  assert_singleton_work("a == b", data, 1024, true)
  let limits = { ..@jmespath.default_limits(), max_steps: 1024, }
  let query = @jmespath.compile("a == b", limits~)
  let deeper = Json::object(Map([("月😀", value)]))
  let invalid = Json::object(Map([("a", deeper), ("b", deeper)]))
  let error = try {
    query.search(invalid) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some((d.code, d.message))
  }
  assert_eq(error, Some(("limit_exceeded", "JSON value exceeds depth 256")))
  assert_eq(query.search(data), Json::boolean(true))
}

///|
test "single member object membership keeps exact work" {
  let cases = [
    ("{\"a\":[{\"x\":1},{\"x\":2}],\"b\":{\"x\":2}}", 11, true),
    ("{\"a\":[{\"x\":1},{\"x\":2}],\"b\":{\"x\":3}}", 11, false),
    ("{\"a\":[{\"y\":2},{\"x\":2}],\"b\":{\"x\":2}}", 10, true),
    (
      "{\"a\":[{\"x\":[1,2]},{\"x\":{\"k\":1}}],\"b\":{\"x\":{\"k\":1}}}", 13, true,
    ),
    ("{\"a\":[{\"x\":1,\"y\":2}],\"b\":{\"x\":1,\"y\":2}}", 9, true),
    ("{\"a\":[{\"\":1}],\"b\":{\"\":1}}", 6, true),
    ("{\"a\":[{\"\":1}],\"b\":{\"\":2}}", 6, false),
  ]
  for item in cases {
    let (text, required, expected) = item
    assert_singleton_work(
      "contains(a,b)",
      @json.parse(text),
      required,
      expected,
    )
  }
}
