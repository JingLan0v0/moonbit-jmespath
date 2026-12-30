///|
test "string ordering uses Unicode code points across supplementary planes" {
  let data = @json.parse(
    "[\"\\uE000\",\"\\uD800\\uDC00\",\"😀\",\"\\uFFFF\"]",
  )
  let sorted = @json.parse(
    "[\"\\uE000\",\"\\uFFFF\",\"\\uD800\\uDC00\",\"😀\"]",
  )
  assert_eq(@jmespath.search("sort(@)", data), sorted)
  assert_eq(@jmespath.search("min(@)", data), @json.parse("\"\\uE000\""))
  assert_eq(@jmespath.search("max(@)", data), Json::string("😀"))
  assert_eq(@jmespath.search("sort(@)", data), sorted)
  assert_eq(
    data,
    @json.parse("[\"\\uE000\",\"\\uD800\\uDC00\",\"😀\",\"\\uFFFF\"]"),
  )
}

///|
test "expression-reference ordering shares Unicode comparison and preserves ties" {
  let data = @json.parse(
    "[{\"id\":1,\"k\":\"😀\"},{\"id\":2,\"k\":\"\\uE000\"},{\"id\":3,\"k\":\"😀\"}]",
  )
  assert_eq(
    @jmespath.search("sort_by(@, &k)[*].id", data),
    @json.parse("[2,1,3]"),
  )
  assert_eq(@jmespath.search("min_by(@, &k).id", data), Json::number(2.0))
  assert_eq(@jmespath.search("max_by(@, &k).id", data), Json::number(1.0))
}

///|
test "ordering keeps input and reports reference errors before key type checks" {
  let source = "[{\"id\":0,\"k\":true},{\"id\":1,\"k\":false}]"
  let data = @json.parse(source)
  for name in ["sort_by", "min_by", "max_by"] {
    let prefix = name + "(@, &(k || "
    let actual = try {
      @jmespath.search(prefix + "length(`1`)))", data) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.offset))
    }
    assert_eq(actual, Some(("invalid_type", prefix.length())))
  }
  assert_eq(data, @json.parse(source))
  let ties = @json.parse("[{\"id\":0,\"k\":1},{\"id\":1,\"k\":1}]")
  assert_eq(@jmespath.search("sort_by(@, &k)", ties), ties)
  assert_eq(@jmespath.search("min_by(@, &k).id", ties), Json::number(0.0))
  assert_eq(@jmespath.search("max_by(@, &k).id", ties), Json::number(0.0))
}

///|
test "Unicode ordering is prefix-aware and performs no locale normalization" {
  let data = @json.parse(
    "[\"😀x\",\"😀\",\"é\",\"é\",\"a\",\"\",\"A\",\"月\"]",
  )
  assert_eq(
    @jmespath.search("sort(@)", data),
    @json.parse("[\"\",\"A\",\"a\",\"é\",\"é\",\"月\",\"😀\",\"😀x\"]"),
  )
  assert_eq(
    @jmespath.search_json("length(@)", "\"a😀月\""),
    Json::number(3.0),
  )
  assert_eq(
    @jmespath.search_json("reverse(@)", "\"a😀月\""),
    Json::string("月😀a"),
  )
}

///|
test "numeric and collection functions" {
  let data = @json.parse("{\"nums\":[3,-2,8],\"empty\":[]}")
  assert_eq(@jmespath.search("abs(nums[1])", data), @json.parse("2"))
  assert_eq(@jmespath.search("avg(nums)", data), @json.parse("3"))
  assert_eq(@jmespath.search("sum(nums)", data), @json.parse("9"))
  assert_eq(@jmespath.search("max(nums)", data), @json.parse("8"))
  assert_eq(@jmespath.search("min(nums)", data), @json.parse("-2"))
  assert_eq(@jmespath.search("avg(empty)", data), Json::null())
  assert_eq(@jmespath.search("sort(nums)", data), @json.parse("[-2,3,8]"))
}

///|
test "avg returns finite means when its running sum overflows" {
  assert_eq(
    @jmespath.search_json("avg(@)", "[1e308,1e308]"),
    Json::number(1.0e308),
  )
  assert_eq(
    @jmespath.search_json("avg(@)", "[-1e308,-1e308]"),
    Json::number(-1.0e308),
  )
  assert_eq(
    @jmespath.search_json(
      "avg(@)", "[1.7976931348623157e308,1.7976931348623157e308,1.7976931348623157e308]",
    ),
    Json::number(1.7976931348623157e308),
  )
  assert_eq(
    @jmespath.search_json("avg(@)", "[1e308,1e308,1,-1e308,-1e308]"),
    Json::number(0.2),
  )
  let maximum = 1.7976931348623157e308
  let large = 1.0e308
  let mixed = Json::array(
    [large, maximum, large, 1.0, -large, -maximum, -large].map(value => {
      Json::number(value)
    }),
  )
  assert_eq(@jmespath.search("avg(@)", mixed), Json::number(1.0 / 7.0))
  assert_eq(
    @jmespath.search_json("type(avg(@))", "[1e308,1e308]"),
    Json::string("number"),
  )
}

///|
test "avg overflow fallback retains subnormal residuals" {
  let cases : Array[(String, Double)] = [
    ("[1e308,1e308,2e-323,-1e308,-1e308]", 4.9406564584124654e-324),
    ("[2e-323,1e308,1e308,-1e308,-1e308]", 4.9406564584124654e-324),
    ("[1e308,2e-323,1e308,-1e308,-1e308]", 4.9406564584124654e-324),
    ("[1e308,1e308,-1e308,2e-323,-1e308]", 4.9406564584124654e-324),
    ("[1e308,1e308,4e-323,-1e308,-1e308]", 9.8813129168249309e-324),
    ("[1e308,1e308,1e-320,-1e308,-1e308]", 2.0009658656570485e-321),
    ("[1e308,1e308,1e-321,-1e308,-1e308]", 1.9762625833649862e-322),
    ("[1e308,1e308,1e-322,-1e308,-1e308]", 1.9762625833649862e-323),
    ("[-1e308,-1e308,-2e-323,1e308,1e308]", -4.9406564584124654e-324),
    ("[1e308,1e308,5e-324,-1e308,-1e308]", 0.0),
    ("[1e308,1e308,1e-323,-1e308,-1e308]", 0.0),
    ("[1e308,1e308,1,-1e308,-1e308]", 0.2),
  ]
  for entry in cases {
    let (input, expected) = entry
    assert_eq(@jmespath.search_json("avg(@)", input), Json::number(expected))
  }
}

///|
test "string, conversion, object, and variadic functions" {
  let data = @json.parse(
    "{\"word\":\"moonbit\",\"parts\":[\"a\",\"b\"],\"a\":{\"x\":1},\"b\":{\"y\":2}}",
  )
  assert_eq(
    @jmespath.search("contains(word, 'bit')", data),
    Json::boolean(true),
  )
  assert_eq(
    @jmespath.search("starts_with(word, 'moon')", data),
    Json::boolean(true),
  )
  assert_eq(
    @jmespath.search("ends_with(word, 'bit')", data),
    Json::boolean(true),
  )
  assert_eq(@jmespath.search("join('-', parts)", data), Json::string("a-b"))
  assert_eq(@jmespath.search("length(word)", data), @json.parse("7"))
  assert_eq(
    @jmespath.search("merge(a, b)", data),
    @json.parse("{\"x\":1,\"y\":2}"),
  )
  assert_eq(@jmespath.search("to_number('12.5')", data), @json.parse("12.5"))
  assert_eq(@jmespath.search("type(parts)", data), Json::string("array"))
}

///|
test "number conversion validates scalar grammar and preserves whitespace compatibility" {
  for
    text in [
      "[1,2]", "{\"x\":1}", "\"123\"", "true", "null", "", "+1", "01", "1e", "1 2",
      ".5", "NaN", "Infinity", "0x10",
    ] {
    assert_eq(
      @jmespath.search("to_number(@)", Json::string(text)),
      Json::null(),
    )
  }
  for text in ["125", "1.25e2", "125.0", " 125\r\n\t"] {
    assert_eq(
      @jmespath.search("to_number(@)", Json::string(text)),
      Json::number(125.0),
    )
  }
  assert_eq(
    @jmespath.search("to_number(@)", Json::string("-1.25e-2")),
    Json::number(-0.0125),
  )
}

///|
test "number conversion consumes the work budget before parsing long numeric strings" {
  let limits = { ..@jmespath.default_limits(), max_steps: 8, }
  let code = try {
    @jmespath.search("to_number(@)", Json::string("1".repeat(100)), limits~)
    |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
  assert_eq(
    @jmespath.search("to_number(@)", Json::number(12.0), limits~),
    Json::number(12.0),
  )
}

///|
test "function errors are classified" {
  let invalid_type = try {
    @jmespath.search("sum('no')", Json::null()) |> ignore
    false
  } catch {
    _ => true
  }
  let invalid_arity = try {
    @jmespath.search("length()", Json::null()) |> ignore
    false
  } catch {
    _ => true
  }
  let unknown = try {
    @jmespath.search("missing_function(@)", Json::null()) |> ignore
    false
  } catch {
    _ => true
  }
  assert_true(invalid_type && invalid_arity && unknown)
}

///|
test "expression-reference functions map, sort, and select records" {
  let data = @json.parse(
    "{\"people\":[{\"name\":\"Ada\",\"age\":36},{\"name\":\"Lin\",\"age\":28},{\"name\":\"Sam\",\"age\":41}]}",
  )
  assert_eq(
    @jmespath.search("map(&name, people)", data),
    @json.parse("[\"Ada\",\"Lin\",\"Sam\"]"),
  )
  assert_eq(
    @jmespath.search("sort_by(people, &age)[*].name", data),
    @json.parse("[\"Lin\",\"Ada\",\"Sam\"]"),
  )
  assert_eq(
    @jmespath.search("max_by(people, &age).name", data),
    Json::string("Sam"),
  )
  assert_eq(
    @jmespath.search("min_by(people, &age).name", data),
    Json::string("Lin"),
  )
}

///|
test "expression references capture boolean comparison and pipe expressions" {
  let data = @json.parse("[{\"a\":0,\"b\":9},{\"a\":2},{\"b\":3}]")
  assert_eq(@jmespath.search("map(&a || b, @)", data), @json.parse("[0,2,3]"))
  assert_eq(
    @jmespath.search("map(&a > `1`, @)", data),
    @json.parse("[false,true,null]"),
  )
  assert_eq(
    @jmespath.search("map(&a && b, @)", data),
    @json.parse("[9,null,null]"),
  )
  assert_eq(
    @jmespath.search("map(&a || b | to_string(@), @)", data),
    @json.parse("[\"0\",\"2\",\"3\"]"),
  )
}

///|
test "ordering expression references support fallback keys and pipes" {
  let data = @json.parse(
    "[{\"id\":0,\"b\":2},{\"id\":1,\"a\":1},{\"id\":2,\"a\":1}]",
  )
  assert_eq(
    @jmespath.search("sort_by(@, &a || b)[*].id", data),
    @json.parse("[1,2,0]"),
  )
  assert_eq(@jmespath.search("min_by(@, &a || b).id", data), Json::number(1.0))
  assert_eq(@jmespath.search("max_by(@, &a || b).id", data), Json::number(0.0))
  assert_eq(
    @jmespath.search("sort_by(@, &a || b | to_string(@))[*].id", data),
    @json.parse("[1,2,0]"),
  )
}

///|
test "expression reference delimiters nesting and lazy evaluation are preserved" {
  assert_eq(
    @jmespath.search_json("map(&map(&@ > `1`, @), @)", "[[0,2],[3]]"),
    @json.parse("[[false,true],[true]]"),
  )
  assert_eq(
    @jmespath.search_json("map(&`true` || unknown_function(), @)", "[1,2]"),
    @json.parse("[true,true]"),
  )
  assert_eq(
    @jmespath.search_json("map(&`false` && unknown_function(), @)", "[1]"),
    @json.parse("[false]"),
  )
  assert_eq(
    @jmespath.search_json("map(&(@ || `0`), @) | length(@)", "[null,2]"),
    Json::number(2.0),
  )
}

///|
test "map checks result budget before reserving output space" {
  let data = @json.parse("[null,null,null,null]")
  let limits = { ..@jmespath.default_limits(), max_results: 0, }
  let error = try {
    @jmespath.search("map(&@, @)", data, limits~) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(diagnostic) =>
      Some((diagnostic.code, diagnostic.message))
  }
  assert_eq(error, Some(("limit_exceeded", "evaluation exceeds max_results")))
  let limited = { ..@jmespath.default_limits(), max_results: 2, }
  let three = @json.parse("[1,2,3]")
  let two = @json.parse("[1,2]")
  let over = try {
    @jmespath.search("map(&@, @)", three, limits=limited) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(diagnostic) =>
      Some((diagnostic.code, diagnostic.message))
  }
  assert_eq(over, Some(("limit_exceeded", "evaluation exceeds max_results")))
  assert_eq(@jmespath.search("map(&@, @)", two, limits=limited), two)
  assert_eq(
    @jmespath.search_json("map(&map(&@, @)[0], @)", "[[1,2],[3,4]]"),
    @json.parse("[1,3]"),
  )
}

///|
test "compile rejects misplaced references before data-dependent evaluation" {
  for
    (source, offset) in [
      ("&foo", 0),
      ("`true` || &foo", 10),
      ("`false` && &foo", 11),
      ("[&foo]", 1),
      ("[?&foo]", 2),
      ("map((&foo), @)", 5),
      ("map(&(&foo), @)", 6),
    ] {
    let diagnostic = try {
      @jmespath.compile(source) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.offset))
    }
    assert_eq(diagnostic, Some(("syntax", offset)))
  }
  assert_eq(
    @jmespath.search_json("map(&(@ || `0`), @)", "[null,2]"),
    @json.parse("[0,2]"),
  )
  let code = try {
    @jmespath.search_json("length(&foo)", "null") |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("invalid_type"))
}

///|
test "compile rejects split flatten operators before evaluation" {
  for space in [" ", "\t", "\r", "\n", " \r\n "] {
    let split = "[" + space + "]"
    for
      source in [
        split,
        "@" + split,
        "(" + split + ")",
        "map(&" + split + ", @)",
        "`true` || " + split,
        "`false` && " + split,
        "[?@" + split + "]",
        "{x:" + split + "}",
        "'月😀' | " + split,
      ] {
      let code = try {
        @jmespath.compile(source) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some(d.code)
      }
      assert_eq(code, Some("syntax"))
    }
  }
}

///|
test "atomic flatten preserves projection chaining and literal bracket text" {
  for source in ["[]", "@ []", "( [] )", "map(&[], @) | []"] {
    assert_eq(@jmespath.search_json(source, "[[1],[2]]"), @json.parse("[1,2]"))
  }
  assert_eq(
    @jmespath.search_json(
      "items[].values[]", "{\"items\":[{\"values\":[1,2]},{\"values\":[3]}]}",
    ),
    @json.parse("[1,2,3]"),
  )
  assert_eq(@jmespath.search_json("@ [ * ]", "[1,2]"), @json.parse("[1,2]"))
  assert_eq(@jmespath.search_json("@ [ 0 ]", "[1,2]"), Json::number(1.0))
  assert_eq(@jmespath.search_json("@ [ : ]", "[1,2]"), @json.parse("[1,2]"))
  assert_eq(@jmespath.search_json("'[ ]'", "null"), Json::string("[ ]"))
  assert_eq(@jmespath.search_json("`\"[ ]\"`", "null"), Json::string("[ ]"))
  assert_eq(@jmespath.search_json("\"[ ]\"", "{\"[ ]\":3}"), Json::number(3.0))
}

///|
test "avg overflow fallback rounds the final tiny merge once" {
  let cases : Array[(String, Double)] = [
    (
      "[-1e308,-1e308,1.9541027569934084e-308,1e308,-7.003467691027513e-294,1e308]",
      -1.1672446151712489e-294,
    ),
    (
      "[1e308,1e308,-1.9541027569934084e-308,-1e308,7.003467691027513e-294,-1e308]",
      1.1672446151712489e-294,
    ),
  ]
  for entry in cases {
    let (input, expected) = entry
    assert_eq(@jmespath.search_json("avg(@)", input), Json::number(expected))
  }
}

///|
test "string ordering fast path keeps ascii prefixes and non-ascii fallback ordered" {
  let data = @json.parse(
    "[\"zebra\", \"apple\", \"a\", \"aa\", \"é\", \"中\", \"😀\", \"apple2\"]",
  )
  assert_eq(
    @jmespath.search("sort(@)", data),
    @json.parse(
      "[\"a\", \"aa\", \"apple\", \"apple2\", \"zebra\", \"é\", \"中\", \"😀\"]",
    ),
  )
}

///|
test "Unicode comparison resumes after a long ASCII prefix" {
  let prefix = Array::make(300, "a").join("")
  let data = Json::array([
    Json::string(prefix + "😀"),
    Json::string(prefix + "é"),
    Json::string(prefix + "z"),
    Json::string(prefix + "月"),
  ])
  assert_eq(
    @jmespath.search("sort(@)", data),
    Json::array([
      Json::string(prefix + "z"),
      Json::string(prefix + "é"),
      Json::string(prefix + "月"),
      Json::string(prefix + "😀"),
    ]),
  )
  assert_eq(@jmespath.search("min(@)", data), Json::string(prefix + "z"))
  assert_eq(@jmespath.search("max(@)", data), Json::string(prefix + "😀"))
  let shared = Json::array([
    Json::string(prefix + "😀b"),
    Json::string(prefix + "😀a"),
  ])
  assert_eq(
    @jmespath.search("sort(@)", shared),
    Json::array([Json::string(prefix + "😀a"), Json::string(prefix + "😀b")]),
  )
}

///|
test "string length counts scalars after a long ASCII prefix" {
  let prefix = Array::make(300, "a").join("")
  let cases : Array[(String, Int32)] = [
    ("", 0),
    ("abc", 3),
    (prefix, 300),
    (prefix + "é", 301),
    (prefix + "月", 301),
    (prefix + "😀", 301),
    (prefix + "é😀月", 303),
    ("😀", 1),
    ("é😀", 2),
  ]
  for entry in cases {
    let (text, expected) = entry
    let data = Json::string(text)
    assert_eq(
      @jmespath.search("length(@)", data),
      Json::number(expected.to_double()),
    )
    assert_eq(
      @jmespath.search("length(@)", data),
      Json::number(expected.to_double()),
    )
  }
}

///|
test "string length keeps its minimum work boundary" {
  let prefix = Array::make(300, "a").join("")
  let cases : Array[(String, Int32)] = [(prefix, 302), (prefix + "😀", 303)]
  for entry in cases {
    let (text, required) = entry
    let data = Json::string(text)
    for budget in [required, required + 1] {
      let limits = { ..@jmespath.default_limits(), max_steps: budget, }
      assert_eq(
        @jmespath.search("length(@)", data, limits~),
        Json::number((required - 2).to_double()),
      )
    }
    let limits = { ..@jmespath.default_limits(), max_steps: required - 1, }
    let code = try {
      @jmespath.search("length(@)", data, limits~) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("limit_exceeded"))
  }
}

///|
test "numeric membership skips the general equality frame and keeps its work" {
  let cases = [
    ("{\"a\":[5,1,2,3],\"b\":5}", true, 5),
    ("{\"a\":[1,2,3,4,5],\"b\":9}", false, 13),
    ("{\"a\":[\"7\",true,null,{\"x\":[7]},[7],7],\"b\":7}", true, 15),
    ("{\"a\":[-0],\"b\":0}", true, 5),
    ("{\"a\":[1,2,\"3\"],\"b\":\"3\"}", true, 10),
  ]
  for entry in cases {
    let (text, expected, required) = entry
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
  let query = @jmespath.compile("contains(a,b)")
  let data = @json.parse("{\"a\":[1,2,3,4,5],\"b\":9}")
  assert_eq(query.search(data), Json::boolean(false))
  assert_eq(query.search(data), Json::boolean(false))
}

///|
test "contains matches null and boolean needles with the same budget" {
  let cases : Array[(String, Bool, Int32)] = [
    ("{\"a\":[1,null,2],\"b\":null}", true, 7),
    ("{\"a\":[],\"b\":null}", false, 3),
    ("{\"a\":[false,true],\"b\":true}", true, 7),
    ("{\"a\":[1,\"true\"],\"b\":true}", false, 7),
    ("{\"a\":[[true],{\"k\":true},true],\"b\":true}", true, 9),
    ("{\"a\":[null],\"b\":false}", false, 5),
    ("{\"a\":[null,true,false],\"b\":false}", true, 9),
  ]
  for entry in cases {
    let (text, expected, required) = entry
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
  let query = @jmespath.compile("contains(a,b)")
  let data = @json.parse("{\"a\":[null,true,false],\"b\":false}")
  assert_eq(query.search(data), Json::boolean(true))
  assert_eq(query.search(data), Json::boolean(true))
}

///|
test "sort and sort_by retain numeric representations and equal-key order" {
  let data = Json::array([
    Json::number(1.0, repr="1.00"),
    Json::number(1.0, repr="1.0"),
    Json::number(0.5, repr="0.50"),
    Json::number(1.0, repr="1e0"),
  ])
  let source = @jmespath.stringify_bounded(data)
  let sorted = @jmespath.search("sort(@)", data)
  assert_eq(@jmespath.stringify_bounded(sorted), "[0.50,1.00,1.0,1e0]")
  assert_eq(@jmespath.stringify_bounded(data), source)
  let records = Json::array([
    Json::object(
      Map([("id", Json::number(0.0)), ("k", Json::number(1.0, repr="1.00"))]),
    ),
    Json::object(
      Map([("id", Json::number(1.0)), ("k", Json::number(1.0, repr="1.0"))]),
    ),
    Json::object(
      Map([("id", Json::number(2.0)), ("k", Json::number(0.5, repr="0.50"))]),
    ),
    Json::object(
      Map([("id", Json::number(3.0)), ("k", Json::number(1.0, repr="1e0"))]),
    ),
  ])
  let recordSource = @jmespath.stringify_bounded(records)
  assert_eq(
    @jmespath.search("sort_by(@, &k)[*].id", records),
    @json.parse("[2,0,1,3]"),
  )
  let byKey = @jmespath.search("sort_by(@, &k)", records)
  guard byKey is Array(items) else { fail("expected sorted records") }
  assert_eq(
    @jmespath.stringify_bounded(
      Json::array(items.map(item => @jmespath.search("k", item))),
    ),
    "[0.50,1.00,1.0,1e0]",
  )
  assert_eq(@jmespath.stringify_bounded(records), recordSource)
}

///|
test "expression-reference ordering keeps surrogate-pair and long-prefix ties" {
  let prefix = Array::make(300, "a").join("")
  let records = Json::array([
    Json::object(
      Map([("id", Json::number(0.0)), ("k", Json::string(prefix + "😀b"))]),
    ),
    Json::object(
      Map([("id", Json::number(1.0)), ("k", Json::string(prefix + "😀a"))]),
    ),
    Json::object(
      Map([("id", Json::number(2.0)), ("k", Json::string(prefix + "é"))]),
    ),
    Json::object(
      Map([("id", Json::number(3.0)), ("k", Json::string(prefix + "😀a"))]),
    ),
  ])
  assert_eq(
    @jmespath.search("sort_by(@, &k)[*].id", records),
    @json.parse("[2,1,3,0]"),
  )
  let sorted = @jmespath.search("sort_by(@, &k)", records)
  guard sorted is Array(items) else { fail("expected sorted records") }
  for (index, id) in [(0, 2), (1, 1), (2, 3), (3, 0)] {
    assert_eq(
      @jmespath.search("id", items[index]),
      Json::number(id.to_double()),
    )
  }
}

///|
test "small ordering inputs retain validation boundaries and duplicate order" {
  let empty : Array[Json] = []
  assert_eq(
    @jmespath.search("sort_by(@, &k)", Json::array(empty)),
    Json::array(empty),
  )
  assert_eq(@jmespath.search("sort(@)", Json::array(empty)), Json::array(empty))
  let one = @json.parse("[{\"id\":0,\"k\":true}]")
  let error = try {
    @jmespath.search("sort_by(@, &k)", one) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(error, Some("invalid_type"))
  let size_one = @json.parse("[3]")
  assert_eq(@jmespath.search("sort(@)", size_one), size_one)
  let two = @json.parse("[2,1]")
  assert_eq(@jmespath.search("sort(@)", two), @json.parse("[1,2]"))
  let four = @json.parse("[3,1,2,0]")
  assert_eq(@jmespath.search("sort(@)", four), @json.parse("[0,1,2,3]"))
  let duplicate_two = @json.parse("[{\"id\":0,\"k\":1},{\"id\":1,\"k\":1}]")
  assert_eq(
    @jmespath.search("sort_by(@, &k)[*].id", duplicate_two),
    @json.parse("[0,1]"),
  )
  let duplicate_four = @json.parse(
    "[{\"id\":0,\"k\":2},{\"id\":1,\"k\":1},{\"id\":2,\"k\":2},{\"id\":3,\"k\":0}]",
  )
  assert_eq(
    @jmespath.search("sort_by(@, &k)[*].id", duplicate_four),
    @json.parse("[3,1,0,2]"),
  )
}

///|
test "reverse handles supplementary and lone surrogates with trailing ASCII" {
  assert_eq(
    @jmespath.search_json("reverse(@)", "\"a😀b月c\""),
    Json::string("c月b😀a"),
  )
  let lead = (0xD83D).unsafe_to_char().to_string()
  let trail = (0xDE00).unsafe_to_char().to_string()
  let cases : Array[(String, String)] = [
    ("a" + lead + "x", "x" + lead + "a"),
    ("月" + lead + trail + "abc", "cba" + lead + trail + "月"),
    (trail + lead, lead + trail),
    ("x" + trail, trail + "x"),
    ("", ""),
  ]
  for case in cases {
    let (source, expected) = case
    assert_eq(
      @jmespath.search("reverse(@)", Json::string(source)),
      Json::string(expected),
    )
  }
}
