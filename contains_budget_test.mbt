///|
test "membership candidate changes preserve exact work and discard open cursors" {
  let cases = [
    ("{\"a\":[[\"😀\"],[\"later\"]],\"b\":[\"😀\"]}", 8, true),
    ("{\"a\":[[1],[],[\"abcd\"]],\"b\":[\"x\"]}", 15, false),
    ("{\"a\":[[\"a\"],[\"xyz\"]],\"b\":[\"xyz\"]}", 15, true),
    ("{\"a\":[[null],[\"\"],[false]],\"b\":[\"\"]}", 9, true),
    ("{\"a\":[[],[2,1],[1.0],null],\"b\":[1]}", 10, true),
    ("{\"a\":[[null],[false],[\"1\"],[{}]],\"b\":[1]}", 15, false),
    ("{\"a\":[[2],[0],[1]],\"b\":[-0.0]}", 9, true),
    ("{\"a\":[{},[0],[]],\"b\":[]}", 9, true),
    ("{\"a\":[[],{\"x\":1},{}],\"b\":{}}", 9, true),
    ("{\"a\":[[],[0],null],\"b\":{}}", 9, false),
    ("{\"a\":[{},[],null],\"b\":[]}", 7, true),
    (
      "{\"a\":[{\"x\":[0],\"y\":9},{\"x\":[1],\"y\":9}],\"b\":{\"x\":[1],\"y\":9}}",
      15, true,
    ),
    (
      "{\"a\":[{\"x\":0},{\"月😀\":\"ab\"}],\"b\":{\"月😀\":\"ab\"}}", 14,
      true,
    ),
    ("{\"a\":[[0],[0]],\"b\":[1]}", 9, false),
  ]
  for (text, required, expected) in cases {
    let data = @json.parse(text)
    for budget in [required, required + 1] {
      let limits = { ..@jmespath.default_limits(), max_steps: budget, }
      assert_eq(
        @jmespath.search("contains(a,b)", data, limits~),
        Json::boolean(expected),
      )
    }
    let limits = { ..@jmespath.default_limits(), max_steps: required - 1, }
    let code = try {
      @jmespath.search("contains(a,b)", data, limits~) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("limit_exceeded"))
  }
}

///|
test "membership shared children remain charged and recover after failure" {
  let child : Array[Json] = [Json::number(1.0)]
  let shared = Json::array([Json::array(child), Json::array(child)])
  let data = Json::object(Map([("a", Json::array([shared])), ("b", shared)]))
  let limits = { ..@jmespath.default_limits(), max_steps: 9, }
  let query = @jmespath.compile("contains(a,b)", limits~)
  assert_eq(query.search(data), Json::boolean(true))
  child.push(Json::number(2.0))
  let code = try {
    query.search(data) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
  child.pop() |> ignore
  assert_eq(query.search(data), Json::boolean(true))
}

///|
test "membership type arity and empty inputs keep error ordering" {
  let data = @json.parse("{\"a\":[],\"b\":1,\"s\":\"text\"}")
  let cases = [
    ("contains(b,b)", 3, "invalid_type"),
    ("contains(s,b)", 3, "invalid_type"),
    ("contains(b,b)", 2, "limit_exceeded"),
    ("contains(s,b)", 2, "limit_exceeded"),
    ("contains(a)", 2, "invalid_arity"),
    ("contains(a)", 1, "limit_exceeded"),
  ]
  for (source, budget, expected) in cases {
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
    let code = try {
      @jmespath.search(source, data, limits~) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some(expected))
  }
  let limits = { ..@jmespath.default_limits(), max_steps: 3, }
  assert_eq(
    @jmespath.search("contains(a,b)", data, limits~),
    Json::boolean(false),
  )
}

///|
test "numeric membership charges first and last hits and misses at each boundary" {
  let cases : Array[(String, Bool, Int32)] = [
    ("{\"a\":[5,1,2,3],\"b\":5}", true, 5),
    ("{\"a\":[1,2,3,4,5],\"b\":5}", true, 13),
    ("{\"a\":[1,2,3,4,5],\"b\":9}", false, 13),
    ("{\"a\":[\"5\",true,null,{\"x\":5},5],\"b\":5}", true, 13),
    ("{\"a\":[5,1,2,3,4,5],\"b\":5}", true, 5),
  ]
  for (text, expected, required) in cases {
    let data = @json.parse(text)
    for budget in [required, required + 1] {
      let limits = { ..@jmespath.default_limits(), max_steps: budget, }
      assert_eq(
        @jmespath.search("contains(a,b)", data, limits~),
        Json::boolean(expected),
      )
    }
    for budget in [1, required - 1] {
      let limits = { ..@jmespath.default_limits(), max_steps: budget, }
      let code = try {
        @jmespath.search("contains(a,b)", data, limits~) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some(d.code)
      }
      assert_eq(code, Some("limit_exceeded"))
    }
  }
  let data = @json.parse("{\"a\":[1,2,3,4,5],\"b\":9}")
  let limits = { ..@jmespath.default_limits(), max_steps: 13, max_results: 0, }
  assert_eq(
    @jmespath.search("contains(a,b)", data, limits~),
    Json::boolean(false),
  )
}

///|
test "boolean membership charges each visited item once across hit and miss paths" {
  let cases : Array[(String, Bool, Int32)] = [
    ("{\"a\":[true,false,false],\"b\":true}", true, 5),
    ("{\"a\":[true,false,false],\"b\":null}", false, 9),
    ("{\"a\":[1,\"true\",null,false],\"b\":true}", false, 11),
    ("{\"a\":[1,null,3],\"b\":null}", true, 7),
  ]
  for (text, expected, required) in cases {
    let data = @json.parse(text)
    for budget in [required, required + 1] {
      let limits = { ..@jmespath.default_limits(), max_steps: budget, }
      assert_eq(
        @jmespath.search("contains(a,b)", data, limits~),
        Json::boolean(expected),
      )
    }
    for budget in [1, required - 1] {
      let limits = { ..@jmespath.default_limits(), max_steps: budget, }
      let code = try {
        @jmespath.search("contains(a,b)", data, limits~) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some(d.code)
      }
      assert_eq(code, Some("limit_exceeded"))
    }
  }
}

///|
test "boolean membership scans only the affordable prefix and preserves remaining budget" {
  let cases : Array[(String, Bool, Int32)] = [
    ("{\"a\":[true,true,true],\"b\":false}", false, 9),
    ("{\"a\":[true,true,false],\"b\":false}", true, 9),
    ("{\"a\":[true,false,null],\"b\":null}", true, 9),
    ("{\"a\":[false,false,false],\"b\":true}", false, 9),
    ("{\"a\":[null],\"b\":null}", true, 5),
    ("{\"a\":[false],\"b\":null}", false, 5),
    ("{\"a\":[],\"b\":true}", false, 3),
  ]
  for (text, expected, required) in cases {
    let data = @json.parse(text)
    for adjustment in [-2, -1, 0, 1, 2] {
      let limits = {
        ..@jmespath.default_limits(),
        max_steps: required + adjustment,
      }
      if adjustment < 0 {
        let code = try {
          @jmespath.search("contains(a,b)", data, limits~) |> ignore
          None
        } catch {
          @jmespath.JmesPathError(d) => Some(d.code)
        }
        assert_eq(code, Some("limit_exceeded"))
      } else {
        assert_eq(
          @jmespath.search("contains(a,b)", data, limits~),
          Json::boolean(expected),
        )
      }
    }
  }
  let miss_data = @json.parse(
    "{\"a\":[false,false,false],\"b\":true,\"tail\":1}",
  )
  let hit_data = @json.parse("{\"a\":[false,true],\"b\":true,\"tail\":1}")
  let empty_data = @json.parse("{\"a\":[],\"b\":true,\"tail\":1}")
  for
    (query, data, required) in [
      ("contains(a,b) || tail", miss_data, 11),
      ("contains(a,b) && tail", hit_data, 9),
      ("contains(a,b) || tail", empty_data, 5),
    ] {
    for adjustment in [-2, -1, 0, 1, 2] {
      let limits = {
        ..@jmespath.default_limits(),
        max_steps: required + adjustment,
      }
      if adjustment < 0 {
        let code = try {
          @jmespath.search(query, data, limits~) |> ignore
          None
        } catch {
          @jmespath.JmesPathError(d) => Some(d.code)
        }
        assert_eq(code, Some("limit_exceeded"))
      } else {
        assert_eq(@jmespath.search(query, data, limits~), Json::number(1.0))
      }
    }
  }
}

///|
test "single-key object membership preserves scalar work boundaries and fallback order" {
  let cases : Array[(String, Bool, Int32)] = [
    ("{\"a\":[{\"x\":1},{\"x\":2}],\"b\":{\"x\":2}}", true, 11),
    ("{\"a\":[{\"x\":1},{\"x\":2}],\"b\":{\"x\":9}}", false, 11),
    (
      "{\"a\":[{\"k\":\"abc\"},{\"k\":\"abd\"}],\"b\":{\"k\":\"abd\"}}", true, 17,
    ),
    ("{\"a\":[{\"x\":null},{\"x\":false}],\"b\":{\"x\":false}}", true, 11),
    ("{\"a\":[{\"x\":false},{\"x\":true}],\"b\":{\"x\":true}}", true, 11),
    ("{\"a\":[{\"x\":[1]},{\"x\":[2]}],\"b\":{\"x\":[2]}}", true, 13),
    ("{\"a\":[1,{\"x\":2}],\"b\":{\"x\":2}}", true, 9),
  ]
  for (text, expected, required) in cases {
    let data = @json.parse(text)
    for budget in [required, required + 1] {
      let limits = { ..@jmespath.default_limits(), max_steps: budget, }
      assert_eq(
        @jmespath.search("contains(a,b)", data, limits~),
        Json::boolean(expected),
      )
    }
    let limits = { ..@jmespath.default_limits(), max_steps: required - 1, }
    let code = try {
      @jmespath.search("contains(a,b)", data, limits~) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("limit_exceeded"))
  }
}
