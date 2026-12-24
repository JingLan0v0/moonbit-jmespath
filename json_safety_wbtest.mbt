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
