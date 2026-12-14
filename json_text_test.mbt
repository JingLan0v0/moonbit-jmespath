///|
test "bounded JSON parsing preserves escaped punctuation and syntax diagnostics" {
  for
    text in [
      "null", "1.2e-3", "[]", "{}", "{\"x\": [true, false, null]}", "\"[{}]\\\"\\\\\"",
      "\"\\u005b\\u005d\"", "\"月😀\"",
    ] {
    assert_eq(@jmespath.parse_json_bounded(text), @json.parse(text))
  }
  for
    text in [
      "][[[", "[}", "{]", "[1,]", "\"unclosed", "true false", "01", "\"\\q\"",
    ] {
    let code = try {
      @jmespath.parse_json_bounded(text) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("invalid_json"))
  }
}

///|
test "bounded JSON parsing rejects tokens and depth before decoding" {
  for
    text in [
      "[" + "0,".repeat(1000000) + "0]",
      "[".repeat(1025) + "0" + "]".repeat(1025),
    ] {
    let code = try {
      @jmespath.parse_json_bounded(text) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("limit_exceeded"))
  }
  @jmespath.parse_json_bounded("[".repeat(257) + "0" + "]".repeat(257))
  |> ignore
}

///|
test "string token limits count escaped units inside the string scan" {
  let escaped_boundary = "[\"" + "a".repeat(8388606) + "\\\\" + "\"]"
  guard @jmespath.parse_json_bounded(escaped_boundary) is Array(items) else {
    fail("expected array")
  }
  assert_eq(items.length(), 1)
  guard items[0] is String(text) else { fail("expected string") }
  assert_eq(text.length(), 8388607)
  let too_long = "[\"" + "a".repeat(8388607) + "\\\\" + "\"]"
  let code = try {
    @jmespath.parse_json_bounded(too_long) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(code, Some("limit_exceeded"))
}

///|
test "escaped quotes and backslashes keep string boundaries while scanning" {
  for
    text in [
      "\"a\\\"b\"", "\"a\\\\b\"", "\"\\\\\\\"\"", "\"\\u005c\\u0022\"", "[\"x\\\"y\", \"\\\\\"]",
    ] {
    assert_eq(@jmespath.parse_json_bounded(text), @json.parse(text))
  }
  for text in ["\"tail\\", "\"tail\\\\\\"] {
    let code = try {
      @jmespath.parse_json_bounded(text) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(code, Some("invalid_json"))
  }
}
