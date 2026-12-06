///|
fn number_boundary_assert_value(value : Json, expected : Double) -> Unit raise {
  guard value is Number(number, ..) else {
    fail("expected numeric boundary value")
  }
  assert_eq(number, expected)
}

///|
fn number_boundary_parse_error(text : String) -> String? {
  try {
    @jmespath.parse_json_bounded(text) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
}

///|
test "long raw numbers normalize without changing quoted values or keys" {
  let finite = "0." + "0".repeat(100000) + "1e100001"
  number_boundary_assert_value(@jmespath.parse_json_bounded(finite), 1.0)
  number_boundary_assert_value(@jmespath.parse_json_bounded("-" + finite), -1.0)
  let quoted = Json::string("head \"" + finite + "\" tail")
  let raw = "{\"number\":" +
    finite +
    ",\"items\":[" +
    finite +
    ",-" +
    finite +
    "]" +
    ",\"text\":" +
    @jmespath.stringify_bounded(quoted) +
    "," +
    @jmespath.stringify_bounded(Json::string(finite)) +
    ":2}"
  let parsed = @jmespath.parse_json_bounded(raw)
  number_boundary_assert_value(@jmespath.search("number", parsed), 1.0)
  assert_eq(@jmespath.search("items", parsed), @json.parse("[1,-1]"))
  assert_eq(@jmespath.search("text", parsed), quoted)
  guard parsed is Object(fields) else { fail("expected normalized object") }
  assert_eq(fields.get(finite), Some(Json::number(2.0)))
  number_boundary_assert_value(@jmespath.search_json("number", raw), 1.0)
  assert_eq(@jmespath.search_json("text", raw), quoted)
  let duplicate = "{\"x\":1e999,\"x\":" + finite + "}"
  number_boundary_assert_value(@jmespath.search_json("x", duplicate), 1.0)
}

///|
test "long raw overflow preserves transport parsing and finite result rejection" {
  let overflowing = "0." + "0".repeat(65227) + "1e655360"
  for (text, positive) in [(overflowing, true), ("-" + overflowing, false)] {
    guard @jmespath.parse_json_bounded(text) is Number(number, ..) else {
      fail("expected parsed overflow number")
    }
    assert_true(number.is_inf())
    assert_eq(number > 0.0, positive)
    let error = try {
      @jmespath.search_json("@", text) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.message))
    }
    assert_eq(
      error,
      Some(
        ("invalid_value", "non-finite numbers cannot be represented as JSON"),
      ),
    )
  }
  let error = try {
    @jmespath.search_json("type(@)", "[" + overflowing + "]") |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(error, Some("invalid_value"))
  let integer = "1".repeat(1100)
  let error = try {
    @jmespath.search("to_number(@)", Json::string(integer)) |> ignore
    None
  } catch {
    @jmespath.JmesPathError(d) => Some(d.code)
  }
  assert_eq(error, Some("invalid_value"))
}

///|
test "long numeric representations reject wrong values and retain correct text" {
  let overflowing = "0." + "0".repeat(65227) + "1e655360"
  let finite = "0." + "0".repeat(100000) + "1e100001"
  for (wrong, text) in [(1.0e308, overflowing), (0.1, finite)] {
    let forged = Json::number(wrong, repr=text)
    for pretty in [false, true] {
      let error = try {
        @jmespath.stringify_bounded(forged, pretty~) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some(d.code)
      }
      assert_eq(error, Some("invalid_value"))
    }
    let error = try {
      @jmespath.search("@", forged) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(error, Some("invalid_value"))
  }
  let correct = Json::number(1.0, repr=finite)
  for pretty in [false, true] {
    assert_eq(@jmespath.stringify_bounded(correct, pretty~), finite)
  }
  number_boundary_assert_value(@jmespath.search("@", correct), 1.0)
}

///|
test "long number adaptation leaves invalid JSON grammar invalid" {
  let integer = "1" + "0".repeat(1100)
  let finite = "0." + "0".repeat(100000) + "1e100001"
  for
    malformed in [
      "0" + integer,
      "+" + integer,
      "--" + integer,
      integer + ".",
      integer + "e",
      integer + "e+",
      integer + "x",
      integer + " 0",
      "1 " + "0".repeat(1100),
      "[" + finite + " " + finite + "]",
      "[" + finite + ",]",
      "true" + finite,
      "}" + finite,
    ] {
    assert_eq(number_boundary_parse_error(malformed), Some("invalid_json"))
  }
  assert_eq(
    @jmespath.parse_json_bounded(
      @jmespath.stringify_bounded(Json::string(integer)),
    ),
    Json::string(integer),
  )
}

///|
test "ordinary large integer representations and numeric whitespace stay lossless" {
  for text in ["9007199254740993", "9007199254740993" + "0".repeat(200)] {
    let parsed = @jmespath.parse_json_bounded(text)
    assert_eq(@jmespath.stringify_bounded(parsed), text)
    for
      padded in [
        " " + text + "\r\n\t",
        " ".repeat(1024) + text + " ".repeat(1024),
      ] {
      let converted = @jmespath.search("to_number(@)", Json::string(padded))
      assert_eq(@jmespath.stringify_bounded(converted), text)
    }
  }
  for width in [1023, 1024] {
    let numeric = "1." + "0".repeat(width - 2)
    assert_eq(numeric.length(), width)
    number_boundary_assert_value(@jmespath.parse_json_bounded(numeric), 1.0)
    number_boundary_assert_value(
      @jmespath.search("to_number(@)", Json::string(numeric)),
      1.0,
    )
    let malformed = "0" + "1".repeat(width - 1)
    assert_eq(number_boundary_parse_error(malformed), Some("invalid_json"))
    assert_eq(
      @jmespath.search("to_number(@)", Json::string(malformed)),
      Json::null(),
    )
  }
  for repr in [" 1", "1 ", "1,2", "01", "+1"] {
    let error = try {
      @jmespath.stringify_bounded(Json::number(1.0, repr~)) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(error, Some("invalid_value"))
  }
}
