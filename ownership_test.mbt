///|
test "mutating a nested literal result does not change the compiled expression" {
  let query = @jmespath.compile("`{\"items\":[{\"name\":\"original\"}]}`.items")
  let first = query.search(Json::null())
  guard first is Array(items) && items[0] is Object(entry) else {
    fail("expected array of objects")
  }
  entry["name"] = Json::string("changed")
  items.push(Json::null())
  assert_eq(
    query.search(Json::null()),
    @json.parse("[{\"name\":\"original\"}]"),
  )
}

///|
test "compiled queries see live input and recover after rejecting a cycle" {
  let query = @jmespath.compile("items")
  let items : Array[Json] = [Json::number(1.0)]
  let input = Json::object(Map([("items", Json::array(items))]))
  guard query.search(input) is Array(first) else {
    fail("expected items array")
  }
  first.push(Json::number(2.0))
  assert_eq(query.search(input), @json.parse("[1,2]"))
  items.push(input)
  let code = try {
    query.search(input) |> ignore
    "unexpected success"
  } catch {
    @jmespath.JmesPathError(d) => d.code
  }
  assert_eq(code, "limit_exceeded")
  items.pop() |> ignore
  assert_eq(query.search(input), @json.parse("[1,2]"))
}

///|
test "map copies a container literal once per search within the work budget" {
  let limits = { ..@jmespath.default_limits(), max_steps: 37, }
  let query = @jmespath.compile("map(&`[0,1]`, @)", limits~)
  let input = Json::array(Array::make(32, Json::null()))
  for _ in 0..<2 {
    guard query.search(input) is Array(results) && results[0] is Array(first) else {
      fail("expected arrays")
    }
    assert_eq(results.length(), 32)
    assert_eq(results[0], @json.parse("[0,1]"))
    first.push(Json::number(2.0))
  }
  let smaller = { ..limits, max_steps: 36, }
  let retry = @jmespath.compile("map(&`[0,1]`, @)", limits=smaller)
  let code = try {
    retry.search(input) |> ignore
    "unexpected success"
  } catch {
    @jmespath.JmesPathError(d) => d.code
  }
  assert_eq(code, "limit_exceeded")
  assert_eq(retry.search(Json::array([Json::null()])), @json.parse("[[0,1]]"))
}

///|
test "copying a deeply nested literal respects the existing JSON boundary" {
  let source = "[".repeat(256) + "0" + "]".repeat(256)
  let query = @jmespath.compile("`" + source + "`")
  assert_eq(@jmespath.stringify_bounded(query.search(Json::null())), source)
}

///|
test "direct selections revalidate the whole input and only reuse its current subtree" {
  let rows = [Json::number(1.0), Json::number(2.0)]
  let obj : Map[String, Json] = Map([("rows", Json::array(rows))])
  let input = Json::object(obj)
  let query = @jmespath.compile("rows[-1]")
  assert_eq(query.search(input), Json::number(2.0))
  let mut deep = Json::null()
  for _ in 0..<256 {
    deep = Json::array([deep])
  }
  assert_eq(@jmespath.search("@", deep), deep)
  obj["unused"] = deep
  for expression in ["@", "rows", "rows[-1]", "absent", "[0]"] {
    let error = try {
      @jmespath.search(expression, input) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.message))
    }
    assert_eq(error, Some(("limit_exceeded", "JSON value exceeds depth 256")))
  }
  obj.remove("unused")
  rows.push(Json::number(3.0))
  assert_eq(query.search(input), Json::number(3.0))
  let wrapped = try {
    @jmespath.search("[@,@]", deep) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some((d.code, d.message))
  }
  assert_eq(wrapped, Some(("limit_exceeded", "JSON value exceeds depth 256")))
}

///|
test "nested selections recheck siblings and measure constructed intermediates" {
  let rows = [Json::number(1.0)]
  let values = [Json::object(Map([("rows", Json::array(rows))]))]
  let fields = Map([("data", Json::array(values))])
  let input = Json::object(fields)
  let query = @jmespath.compile("data[-1].rows | [0]")
  assert_eq(query.search(input), Json::number(1.0))
  rows[0] = Json::number(2.0)
  assert_eq(query.search(input), Json::number(2.0))
  assert_eq(@jmespath.search("data[1].missing", input), Json::null())
  let mut deep = Json::null()
  for _ in 0..<256 {
    deep = Json::array([deep])
  }
  fields["other"] = deep
  for
    (expr, data) in [
      ("data[0].rows", input),
      ("[[@]] | [0]", deep),
      ("{nested: [@]}.nested", deep),
    ] {
    let error = try {
      @jmespath.search(expr, data) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.message))
    }
    assert_eq(error, Some(("limit_exceeded", "JSON value exceeds depth 256")))
  }
}

///|
test "compiled queries revalidate wide object mutations and recover after a cycle" {
  let entries : Map[String, Json] = Map([])
  for i in 0..<4096 {
    entries["月😀" + i.to_string()] = Json::null()
  }
  let data = Json::object(entries)
  let query = @jmespath.compile("length(@)")
  assert_eq(query.search(data), Json::number(4096.0))
  entries["self"] = data
  let code = try {
    query.search(data) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some((d.code, d.message))
  }
  assert_eq(
    code,
    Some(("limit_exceeded", "JSON value exceeds 1000000 expanded nodes")),
  )
  entries["self"] = Json::string("recovered")
  assert_eq(query.search(data), Json::number(4097.0))
  for pretty in [false, true] {
    let decoded = @jmespath.parse_json_bounded(
      @jmespath.stringify_bounded(data, pretty~),
    )
    assert_eq(@jmespath.search("self", decoded), Json::string("recovered"))
    assert_eq(query.search(decoded), Json::number(4097.0))
  }
}
