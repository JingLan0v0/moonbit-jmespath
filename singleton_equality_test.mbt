///|
fn singleton_test_value(value : Json, depth : Int32) -> Json {
  let mut current = value
  for _ in 0..<depth {
    current = Json::array([current])
  }
  current
}

///|
fn assert_singleton_work(
  source : String,
  data : Json,
  required : Int32,
  expected : Bool,
) -> Unit raise {
  for budget in [required, required + 1] {
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
    assert_eq(@jmespath.search(source, data, limits~), Json::boolean(expected))
  }
  let limits = { ..@jmespath.default_limits(), max_steps: required - 1, }
  let error = try {
    @jmespath.search(source, data, limits~) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some((d.code, d.message))
  }
  assert_eq(error, Some(("limit_exceeded", "evaluation exceeds max_steps")))
}

///|
test "singleton array descent resumes wide array and object siblings" {
  for depth in [0, 1, 64, 254] {
    let shared = singleton_test_value(Json::number(1.0), depth)
    let left = Json::array([shared, Json::number(2.0)])
    let right = Json::array([shared, Json::number(3.0)])
    assert_singleton_work(
      "a == b",
      Json::object(Map([("a", left), ("b", right)])),
      depth + 6,
      false,
    )
    let left = Json::object(Map([("x", shared), ("y", Json::number(2.0))]))
    let right = Json::object(Map([("x", shared), ("y", Json::number(3.0))]))
    assert_singleton_work(
      "a == b",
      Json::object(Map([("a", left), ("b", right)])),
      depth + 8,
      false,
    )
    let text = Json::string("late".repeat(1000))
    let left = Json::array([
      singleton_test_value(Json::number(0.0), depth),
      text,
    ])
    let right = Json::array([shared, text])
    assert_singleton_work(
      "a == b",
      Json::object(Map([("a", left), ("b", right)])),
      depth + 5,
      false,
    )
  }
}

///|
test "singleton membership switches shape and recovers after exhaustion" {
  let miss = singleton_test_value(Json::number(0.0), 64)
  let hit = singleton_test_value(Json::number(1.0), 64)
  let items = [miss, Json::array([]), Json::number(1.0), hit]
  let data = Json::object(Map([("a", Json::array(items)), ("b", hit)]))
  assert_singleton_work("contains(a,b)", data, 139, true)
  let limits = { ..@jmespath.default_limits(), max_steps: 139, }
  let query = @jmespath.compile("contains(a,b)", limits~)
  let more = Json::object(
    Map([("a", Json::array([miss, miss, ..items])), ("b", hit)]),
  )
  let code = try {
    query.search(more) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
  assert_eq(query.search(data), Json::boolean(true))
}

///|
test "singleton equality preserves JSON input depth guard and recovery" {
  let value = singleton_test_value(Json::number(1.0), 255)
  let data = Json::object(Map([("a", value), ("b", value)]))
  assert_singleton_work("a == b", data, 259, true)
  let limits = { ..@jmespath.default_limits(), max_steps: 259, }
  let query = @jmespath.compile("a == b", limits~)
  let deeper = Json::array([value])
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
