///|
test "quote search after a long prefix preserves escaped delimiters" {
  for n in [31, 32, 33, 95, 96, 1024] {
    let prefix = "x".repeat(n)
    for tail in ["", "\\\"[{", "\\\\", "月😀\\\"}", "\\u0022"] {
      let source = "[\"" + prefix + tail + "\",{\"next\":true}]"
      assert_eq(parse_json_bounded(source), @json.parse(source))
    }
  }
}

///|
test "escaped quotes count both source units at the token boundary" {
  let prefix = "[\"" + "a".repeat(8388606)
  assert_false(preflight_json_text(prefix + "\\\"\"]"))
  assert_false(preflight_json_text(prefix + "a\\"))
  for suffix in ["a\\\"\"]", "\\\"a\"]", "a\\\\\"]"] {
    let error = try {
      preflight_json_text(prefix + suffix) |> ignore
      None
    } catch {
      JmesPathError(d) => Some((d.code, d.offset, d.message))
    }
    assert_eq(
      error,
      Some(("limit_exceeded", 0, "JSON string token exceeds 8 Mi source units")),
    )
  }
}

///|
test "text preflight string source limit is inclusive and escape-aware" {
  preflight_json_text("\"" + "a".repeat(8388608) + "\"") |> ignore
  let code = try {
    preflight_json_text("\"" + "a".repeat(8388609) + "\"") |> ignore
    None
  } catch {
    JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
  preflight_json_text("\"" + "[".repeat(2000) + "\"") |> ignore
  preflight_json_text("\"" + "\\\"".repeat(2000) + "\"") |> ignore
}

///|
test "text preflight counts duplicate keys and inclusive token boundary" {
  preflight_json_text("[" + "0,".repeat(999998) + "0]") |> ignore
  let code = try {
    preflight_json_text("{" + "\"x\":0,".repeat(500000) + "\"x\":0}") |> ignore
    None
  } catch {
    JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
}

///|
test "text preflight finds only long number candidates outside strings" {
  let short = "1" + "0".repeat(1022)
  let long = "-" + short
  assert_false(preflight_json_text(short))
  assert_true(preflight_json_text(long))
  let quoted = Json::string(long + "\"\\🦊").stringify()
  assert_false(preflight_json_text("[" + quoted + ",12]"))
  assert_false(preflight_json_text("[" + short + "," + short + "]"))
  assert_true(preflight_json_text("{\"n\": [0, " + long + "]}"))
  let source = "{\"n\":" + long + "e-1022}"
  assert_eq(
    parse_json_bounded(source),
    Json::object(Map([("n", Json::number(-1.0))])),
  )
}
