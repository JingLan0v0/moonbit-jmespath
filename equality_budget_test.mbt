///|
test "structural equality and membership preserve exact work budgets" {
  let cases = [
    ("a == b", "{\"a\":[1,2],\"b\":[1,2]}", 6, true),
    ("a == b", "{\"a\":[1,2],\"b\":[0,2]}", 5, false),
    ("a == b", "{\"a\":[1],\"b\":[1,2]}", 4, false),
    ("a == b", "{\"a\":{\"x\":1,\"y\":2},\"b\":{\"y\":2,\"x\":1}}", 8, true),
    (
      "a == b", "{\"a\":{\"月😀\":\"ab\"},\"b\":{\"月😀\":\"ab\"}}", 10, true,
    ),
    ("a == b", "{\"a\":{\"x\":1},\"b\":{\"y\":1}}", 5, false),
    ("a != b", "{\"a\":[1,2],\"b\":[0,2]}", 5, true),
    ("contains(a,b)", "{\"a\":[[1,2],[3,4]],\"b\":[3,4]}", 10, true),
    ("contains(a,b)", "{\"a\":[[1,2],[3,4]],\"b\":[1,2]}", 7, true),
    ("a == b", "{\"a\":[],\"b\":[]}", 4, true),
    ("a == b", "{\"a\":{},\"b\":{}}", 4, true),
    ("a == b", "{\"a\":[],\"b\":[1]}", 4, false),
    ("a == b", "{\"a\":{},\"b\":[]}", 4, false),
    ("a == b", "{\"a\":[[],1],\"b\":[[],2]}", 6, false),
    ("a == b", "{\"a\":[[],[]],\"b\":[[],[]]}", 6, true),
    ("a == b", "{\"a\":{\"x\":{},\"y\":1},\"b\":{\"x\":{},\"y\":2}}", 8, false),
    ("contains(a,b)", "{\"a\":[[],{}],\"b\":[]}", 5, true),
    ("contains(a,b)", "{\"a\":[[],{}],\"b\":{}}", 7, true),
    ("a != b", "{\"a\":[],\"b\":[]}", 4, false),
  ]
  for (source, input, required, expected) in cases {
    let data = @json.parse(input)
    for budget in [required, required + 1] {
      let limits = { ..@jmespath.default_limits(), max_steps: budget, }
      assert_eq(
        @jmespath.search(source, data, limits~),
        Json::boolean(expected),
      )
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
}

///|
test "equality revisits shared array children and recovers after work exhaustion" {
  let child : Array[Json] = [Json::number(1.0)]
  let shared = Json::array([Json::array(child), Json::array(child)])
  let data = Json::object(Map([("a", shared), ("b", shared)]))
  let limits = { ..@jmespath.default_limits(), max_steps: 8, }
  let query = @jmespath.compile("a == b", limits~)
  assert_eq(query.search(data), Json::boolean(true))
  child.push(Json::number(2.0))
  let error = try {
    query.search(data) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(error, Some("limit_exceeded"))
  child.pop() |> ignore
  assert_eq(query.search(data), Json::boolean(true))
}

///|
test "equality short circuits before later strings and object keys are charged" {
  let text = Json::string("x".repeat(10000))
  let limits = { ..@jmespath.default_limits(), max_steps: 5, }
  let query = @jmespath.compile("a == b", limits~)
  let equal = @json.parse("{\"a\":[1,2],\"b\":[1,2]}")
  let error = try {
    query.search(equal) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(error, Some("limit_exceeded"))
  let different = Json::object(
    Map([
      ("a", Json::array([Json::number(0.0), text])),
      ("b", Json::array([Json::number(1.0), text])),
    ]),
  )
  assert_eq(query.search(different), Json::boolean(false))
  let key = "k".repeat(10000)
  let objects = Json::object(
    Map([
      ("a", Json::object(Map([("x", Json::number(0.0)), (key, text)]))),
      ("b", Json::object(Map([("x", Json::number(1.0)), (key, text)]))),
    ]),
  )
  let object_limits = { ..limits, max_steps: 6, }
  assert_eq(
    @jmespath.search("a == b", objects, limits=object_limits),
    Json::boolean(false),
  )
}

///|
test "empty container equality leaves inputs intact" {
  let data = @json.parse("{\"rows\":[[],{},\"x\"],\"empty\":[],\"object\":{}}")
  let result = @jmespath.search(
    "rows[0] == `[]` && rows[1] == `{}` && empty == `[]` && object == `{}`", data,
  )
  assert_eq(result, Json::boolean(true))
  guard data is Object(root) else { fail("expected object input") }
  guard root["rows"] is Array(rows) else { fail("expected rows array") }
  assert_eq(rows.length(), 3)
  assert_true(rows[0] is Array(items) && items.is_empty())
  assert_true(rows[1] is Object(fields) && fields.is_empty())
  assert_true(root["empty"] is Array(values) && values.is_empty())
  assert_true(root["object"] is Object(entries) && entries.is_empty())
}
