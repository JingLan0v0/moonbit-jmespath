///|
test "join outputs around 64Ki retain five step Unicode semantics and input values" {
  let left = "x".repeat(32766)
  for units in [65535, 65536, 65537] {
    let right = "x".repeat(units - 32768)
    let expected = left + "😀" + right
    assert_eq(expected.length(), units)
    let input = Json::object(
      Map([
        ("a", Json::string("😀")),
        ("b", Json::array([Json::string(left), Json::string(right)])),
      ]),
    )
    let unchanged = Json::object(
      Map([
        ("a", Json::string("😀")),
        ("b", Json::array([Json::string(left), Json::string(right)])),
      ]),
    )
    for budget in [4, 5, 6] {
      let limits = {
        ..@jmespath.default_limits(),
        max_steps: budget,
        max_results: 0,
      }
      let query = @jmespath.compile("join(a,b)", limits~)
      if budget < 5 {
        let error = try {
          query.search(input) |> ignore
          None
        } catch {
          @jmespath.JmesPathError(d) => Some((d.code, d.message))
        }
        assert_eq(
          error,
          Some(("limit_exceeded", "evaluation exceeds max_steps")),
        )
      } else {
        assert_eq(query.search(input), Json::string(expected))
      }
      assert_eq(input, unchanged)
    }
  }
}

///|
test "join intermediate 16Mi inclusive limit preserves work and type error priority" {
  let separator = "😀".repeat(262144)
  assert_eq(separator.length(), 524288)
  assert_eq(32 * separator.length(), 16777216)
  let source = "type(join(a,b))"
  let inclusive = Json::object(
    Map([
      ("a", Json::string(separator)),
      ("b", Json::array(Array::make(33, Json::string("")))),
    ]),
  )
  // Four AST visits plus 33 elements. type reads the intermediate's tag;
  // it deliberately avoids flattening or serializing the 16Mi string.
  for budget in [36, 37, 38] {
    let limits = {
      ..@jmespath.default_limits(),
      max_steps: budget,
      max_results: 0,
    }
    let query = @jmespath.compile(source, limits~)
    if budget < 37 {
      let error = try {
        query.search(inclusive) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.message, d.offset))
      }
      assert_eq(
        error,
        Some(("limit_exceeded", "evaluation exceeds max_steps", 5)),
      )
    } else {
      assert_eq(query.search(inclusive), Json::string("string"))
    }
  }
  for
    (tail, code, message) in [
      (Json::string(""), "limit_exceeded", "join exceeds string size budget"),
      (Json::boolean(false), "invalid_type", "invalid argument type for join"),
    ] {
    let items = Array::make(33, Json::string(""))
    items.push(tail)
    let input = Json::object(
      Map([("a", Json::string(separator)), ("b", Json::array(items))]),
    )
    for budget in [37, 38] {
      let limits = {
        ..@jmespath.default_limits(),
        max_steps: budget,
        max_results: 0,
      }
      let query = @jmespath.compile(source, limits~)
      let error = try {
        query.search(input) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.message, d.offset))
      }
      assert_eq(
        error,
        Some(
          if budget < 38 {
            ("limit_exceeded", "evaluation exceeds max_steps", 5)
          } else {
            (code, message, 5)
          },
        ),
      )
    }
  }
}
