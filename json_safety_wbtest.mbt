///|
test "single-key objects retain escaped key costs and nesting depth" {
  let escaped = Json::object(Map([("\n/\"", Json::null())]))
  let size = measure_json(escaped, false)
  assert_eq((size.nodes, size.units), (2, 22))
  let mut tree = Json::object({})
  for _ in 0..<256 {
    tree = Json::object(Map([("child", tree)]))
  }
  assert_eq(measure_json(tree, false).nodes, 257)
  let reason = try {
    measure_json(tree, true, initial_depth=1) |> ignore
    None
  } catch {
    JmesPathError(d) => Some((d.code, d.message))
  }
  assert_eq(reason, Some(("limit_exceeded", "JSON value exceeds depth 256")))
}

///|
test "JSON string estimates reserve escapes and UTF-16 units at the boundary" {
  let text = "a月😀\u0000\"\\/"
  let exact : JsonBudget = { nodes: 0, units: 16777216 - 18, }
  exact.string(text)
  assert_eq(exact.units, 16777216)
  for
    (remaining, message) in [
      (17, "JSON output estimate exceeds 16 Mi UTF-16 units"),
      (7, "JSON string exceeds size budget"),
    ] {
    let budget : JsonBudget = { nodes: 0, units: 16777216 - remaining, }
    let diagnostic = try {
      budget.string(text)
      None
    } catch {
      JmesPathError(d) => Some((d.code, d.offset, d.message))
    }
    assert_eq(diagnostic, Some(("limit_exceeded", 0, message)))
  }
}

///|
test "JSON object key estimates reserve escapes and member punctuation at the boundary" {
  let key = "a月😀\u0000\"\\/"
  let exact : JsonBudget = { nodes: 0, units: 16777216 - 21, }
  exact.key(key)
  assert_eq(exact.units, 16777216)
  for
    (remaining, message) in [
      (20, "JSON output estimate exceeds 16 Mi UTF-16 units"),
      (7, "JSON string exceeds size budget"),
    ] {
    let budget : JsonBudget = { nodes: 0, units: 16777216 - remaining, }
    let diagnostic = try {
      budget.key(key)
      None
    } catch {
      JmesPathError(d) => Some((d.code, d.offset, d.message))
    }
    assert_eq(diagnostic, Some(("limit_exceeded", 0, message)))
  }
}

///|
test "long JSON keys precheck fixed overhead before scanning" {
  let key = "k".repeat(100000)
  let exact : JsonBudget = { nodes: 0, units: 16777216 - (key.length() + 5), }
  exact.key(key)
  assert_eq(exact.units, 16777216)
  for remaining in [key.length(), key.length() + 1, key.length() + 4] {
    let budget : JsonBudget = { nodes: 0, units: 16777216 - remaining, }
    let diagnostic = try {
      budget.key(key)
      None
    } catch {
      JmesPathError(d) => Some((d.code, d.offset, d.message))
    }
    assert_eq(
      diagnostic,
      Some(
        ("limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units"),
      ),
    )
  }
}

///|
test "long escaped JSON strings stop once the accumulated budget is exhausted" {
  let suffix = "a".repeat(99999)
  for (text, extra) in [("\u0000" + suffix, 5), ("\"" + suffix, 1)] {
    let length = text.length()
    let exact : JsonBudget = {
      nodes: 0,
      units: 16777216 - (length + 2 + extra),
    }
    exact.string(text)
    assert_eq(exact.units, 16777216)
    let budget : JsonBudget = {
      nodes: 0,
      units: 16777216 - (length + 2 + extra - 1),
    }
    let diagnostic = try {
      budget.string(text)
      None
    } catch {
      JmesPathError(d) => Some((d.code, d.offset, d.message))
    }
    assert_eq(
      diagnostic,
      Some(
        ("limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units"),
      ),
    )
  }
}

///|
test "JSON accounting counts shared arrays through each container path" {
  let child = Json::array([Json::null(), Json::array([])])
  let root = Json::array([
    child,
    Json::object(Map([("月😀", child)])),
    Json::boolean(true),
  ])
  let compact = measure_json(root, false)
  assert_eq((compact.nodes, compact.units), (9, 42))
  let pretty = measure_json(root, true)
  assert_eq((pretty.nodes, pretty.units), (9, 120))
  let wrapped = measure_json(root, true, initial_depth=1)
  assert_eq((wrapped.nodes, wrapped.units), (9, 150))
}

///|
test "wide shared arrays stop after the inclusive expanded node limit" {
  let child = Json::array(Array::make(499998, Json::null()))
  let items = [child, child, Json::null()]
  let root = Json::array(items)
  assert_eq(measure_json(root, false).nodes, 1000000)
  items.push(Json::null())
  let diagnostic = try {
    measure_json(root, false) |> ignore
    None
  } catch {
    JmesPathError(d) => Some((d.code, d.message))
  }
  assert_eq(
    diagnostic,
    Some(("limit_exceeded", "JSON value exceeds 1000000 expanded nodes")),
  )
}

///|
test "shared object values count toward the inclusive expanded node limit" {
  let shared = Json::object(Map([("a", Json::null())]))
  let items = Array::make(499999, shared)
  let root = Json::array(items)
  assert_eq(measure_json(root, false).nodes, 999999)
  items.push(Json::null())
  assert_eq(measure_json(root, false).nodes, 1000000)
  items.push(Json::null())
  let diagnostic = try {
    measure_json(root, false) |> ignore
    None
  } catch {
    JmesPathError(d) => Some((d.code, d.message))
  }
  assert_eq(
    diagnostic,
    Some(("limit_exceeded", "JSON value exceeds 1000000 expanded nodes")),
  )
}

///|
test "alternating JSON containers preserve the depth boundary" {
  let mut value = Json::string("leaf")
  for index in 0..<255 {
    value = if index % 2 == 0 {
      Json::object(Map([("child", value), ("empty", Json::null())]))
    } else {
      Json::array([value, Json::null()])
    }
  }
  let root = Array::make(8, Json::null())
  root[0] = value
  let narrow = Json::array(root)
  assert_eq(measure_json(narrow, false).nodes, 519)
  let deep_root = Array::make(8, Json::null())
  deep_root[0] = narrow
  let too_deep = Json::array(deep_root)
  let diagnostic = try {
    measure_json(too_deep, false) |> ignore
    None
  } catch {
    JmesPathError(d) => Some((d.code, d.message))
  }
  assert_eq(
    diagnostic,
    Some(("limit_exceeded", "JSON value exceeds depth 256")),
  )
}

///|
test "wide root pretty budgets retain indentation and separators" {
  let array = Json::array(Array::make(8, Json::null()))
  let array_budget = measure_json(array, true)
  assert_eq((array_budget.nodes, array_budget.units), (9, 86))
  let indented_array = measure_json(array, true, initial_depth=1)
  assert_eq((indented_array.nodes, indented_array.units), (9, 106))
  let entries : Map[String, Json] = Map([])
  for i in 0..<8 {
    entries.set(i.to_string(), Json::null())
  }
  let object = Json::object(entries)
  let object_budget = measure_json(object, true)
  assert_eq((object_budget.nodes, object_budget.units), (9, 126))
  let indented_object = measure_json(object, true, initial_depth=1)
  assert_eq((indented_object.nodes, indented_object.units), (9, 146))
  let compact_array = measure_json(array, false)
  assert_eq((compact_array.nodes, compact_array.units), (9, 50))
  let compact_object = measure_json(object, false)
  assert_eq((compact_object.nodes, compact_object.units), (9, 90))
}

///|
test "wide pretty nested arrays reject output beyond 16 Mi UTF-16 units" {
  let mut inner = Json::array(Array::make(600000, Json::null()))
  for _ in 0..<10 {
    inner = Json::array([inner])
  }
  let items = Array::make(8, Json::null())
  items[0] = inner
  let root = Json::array(items)
  let diagnostic = try {
    measure_json(root, true) |> ignore
    None
  } catch {
    JmesPathError(d) => Some((d.code, d.offset, d.message))
  }
  let expected = Some(
    ("limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units"),
  )
  assert_eq(diagnostic, expected)
  let output_diagnostic = try {
    stringify_bounded(root, pretty=true) |> ignore
    None
  } catch {
    JmesPathError(d) => Some((d.code, d.offset, d.message))
  }
  assert_eq(output_diagnostic, expected)
}

///|
test "single-element array chains keep their compact measurement counts" {
  let mut value : Json = Json::number(1.0)
  for _ in 0..<64 {
    value = Json::array([value])
  }
  let budget = measure_json(value, false)
  assert_eq((budget.nodes, budget.units), (65, 224))
  assert_eq(stringify_bounded(value).length(), 129)
}

///|
test "single-element array chains keep depth, node and output limits" {
  let mut deep : Json = Json::null()
  for _ in 0..<257 {
    deep = Json::array([deep])
  }
  let depth_diagnostic = try {
    measure_json(deep, false) |> ignore
    None
  } catch {
    JmesPathError(d) => Some((d.code, d.offset, d.message))
  }
  assert_eq(
    depth_diagnostic,
    Some(("limit_exceeded", 0, "JSON value exceeds depth 256")),
  )
  let mut chain : Json = Json::number(1.0)
  for _ in 0..<64 {
    chain = Json::array([chain])
  }
  let exact : JsonBudget = { nodes: 0, units: 16777216 - 224, }
  measure_json_compact(chain, 0, exact)
  assert_eq((exact.nodes, exact.units), (65, 16777216))
  let tight : JsonBudget = { nodes: 0, units: 16777216 - 223, }
  let output_diagnostic = try {
    measure_json_compact(chain, 0, tight)
    None
  } catch {
    JmesPathError(d) => Some((d.code, d.offset, d.message))
  }
  assert_eq(
    output_diagnostic,
    Some(
      ("limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units"),
    ),
  )
  let node_tight : JsonBudget = { nodes: 999999, units: 0, }
  let node_diagnostic = try {
    measure_json_compact(chain, 0, node_tight)
    None
  } catch {
    JmesPathError(d) => Some((d.code, d.offset, d.message))
  }
  assert_eq(
    node_diagnostic,
    Some(("limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes")),
  )
}

///|
test "small container roots keep iterative and compact accounting aligned" {
  let value = Json::object(
    Map([
      (
        "a",
        Json::array([
          Json::array([Json::string("k")]),
          Json::number(1.5),
          Json::null(),
        ]),
      ),
      ("b", Json::array(Array::make(8, Json::number(1.5)))),
    ]),
  )
  let iter : JsonBudget = { nodes: 0, units: 0, }
  let comp : JsonBudget = { nodes: 0, units: 0, }
  measure_json_iterative(value, false, 0, iter)
  measure_json_compact(value, 0, comp)
  assert_eq((iter.nodes, iter.units), (comp.nodes, comp.units))
  let measured = measure_json(value, false)
  assert_eq((measured.nodes, measured.units), (comp.nodes, comp.units))
}

///|
test "wide null objects account for escaped key lengths at the budget boundary" {
  let entries : Map[String, Json] = Map([])
  let values : Array[Json] = [
    Json::null(),
    Json::boolean(true),
    Json::boolean(false),
  ]
  let mut expected = 2
  for i in 0..<1023 {
    let key = "k" + i.to_string()
    entries[key] = values[i % 3]
    expected += key.length() + 10
  }
  let tail = "\u0001\"\\/"
  entries[tail] = Json::null()
  expected += tail.length() + 10 + 8
  assert_eq(tail.length(), 4)
  let value = Json::object(entries)
  let size = measure_json(value, false)
  assert_eq((size.nodes, size.units), (1025, expected))
  let exact : JsonBudget = { nodes: 0, units: 16777216 - expected, }
  measure_json_compact(value, 0, exact)
  assert_eq((exact.nodes, exact.units), (1025, 16777216))
  for
    (missing, message) in [
      (1, "JSON output estimate exceeds 16 Mi UTF-16 units"),
      (5, "JSON output estimate exceeds 16 Mi UTF-16 units"),
      (6, "JSON output estimate exceeds 16 Mi UTF-16 units"),
      (9, "JSON output estimate exceeds 16 Mi UTF-16 units"),
      (13, "JSON output estimate exceeds 16 Mi UTF-16 units"),
      (14, "JSON output estimate exceeds 16 Mi UTF-16 units"),
      (18, "JSON output estimate exceeds 16 Mi UTF-16 units"),
      (19, "JSON string exceeds size budget"),
    ] {
    let budget : JsonBudget = {
      nodes: 0,
      units: 16777216 - (expected - missing),
    }
    let diagnostic = try {
      measure_json_compact(value, 0, budget)
      None
    } catch {
      JmesPathError(d) => Some((d.code, d.offset, d.message))
    }
    assert_eq(diagnostic, Some(("limit_exceeded", 0, message)))
  }
}
