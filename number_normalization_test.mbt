///|
fn normalization_assert_work(text : String, expected : Json) -> Unit raise {
  let required = text.length() + 2
  for budget in [required - 1, required, required + 1] {
    let limits = { ..@jmespath.default_limits(), max_steps: budget, }
    let query = @jmespath.compile("to_number(@)", limits~)
    if budget < required {
      let error = try {
        query.search(Json::string(text)) |> ignore
        None
      } catch {
        @jmespath.JmesPathError(d) => Some((d.code, d.message))
      }
      assert_eq(error, Some(("limit_exceeded", "evaluation exceeds max_steps")))
    } else {
      assert_eq(query.search(Json::string(text)), expected)
    }
  }
}

///|
fn normalization_assert_value(value : Json, expected : Double) -> Unit raise {
  guard value is Number(number, ..) else { fail("expected normalized number") }
  assert_eq(number, expected)
}

///|
test "long coefficient regions preserve both sides of the decimal point" {
  // Expected values are exact integers or binary fractions, independent of
  // the production normalization algorithm and its coefficient boundaries.
  let zeros = "0".repeat(1100)
  let cases = [
    ("12345" + zeros + "E-001100", 12345.0),
    ("123.25" + zeros + "e+0", 123.25),
    ("1.25" + zeros, 1.25),
    ("120.03125" + zeros + "E+000", 120.03125),
    ("12345." + zeros, 12345.0),
    ("1234.5" + zeros, 1234.5),
    ("125" + zeros + ".0000e-1100", 125.0),
    ("1" + zeros + ".0000e-1100", 1.0),
    ("0." + zeros + "125e1103", 125.0),
    ("0." + zeros + "5e1101", 5.0),
    ("-123.25" + zeros + "E+000", -123.25),
    (" \t-0." + zeros + "125E+001103\r\n ", -125.0),
    (" \r\n-12345" + zeros + "e-1100\t", -12345.0),
  ]
  for (text, expected) in cases {
    normalization_assert_value(
      @jmespath.search("to_number(@)", Json::string(text)),
      expected,
    )
    normalization_assert_value(@jmespath.search_json("@", text), expected)
  }
}

///|
test "normalization threshold preserves exact work and compiled query recovery" {
  for width in [1023, 1024] {
    let token = "123.25" + "0".repeat(width - 6)
    assert_eq(token.length(), width)
    normalization_assert_work(token, Json::number(123.25))
    normalization_assert_work(" \t" + token + "\r\n ", Json::number(123.25))
    normalization_assert_value(@jmespath.parse_json_bounded(token), 123.25)
    let limits = {
      ..@jmespath.default_limits(),
      max_steps: token.length() + 2,
    }
    let query = @jmespath.compile("to_number(@)", limits~)
    assert_eq(query.search(Json::string(token)), Json::number(123.25))
    // The extra allowed whitespace still costs one step before parsing.
    let error = try {
      query.search(Json::string(token + " ")) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.message))
    }
    assert_eq(error, Some(("limit_exceeded", "evaluation exceeds max_steps")))
    assert_eq(query.search(Json::string(token)), Json::number(123.25))
    assert_eq(query.search(Json::string("12")), Json::number(12.0))
  }
}

///|
test "invalid long coefficients fail grammar before magnitude shortcuts" {
  let token = "123.25" + "0".repeat(1100)
  // Every character is in to_number's whitelist. Complete scanning is charged
  // even when the eventual numeric grammar is invalid or its prefix is huge.
  for
    malformed in [
      "0" + token,
      "+" + token,
      "--" + token,
      token + ".",
      token + "e+",
      token + "e2.5",
      " \t-" + token + "E+999e0\r\n",
    ] {
    normalization_assert_work(malformed, Json::null())
    let error = try {
      @jmespath.parse_json_bounded(malformed) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some(d.code)
    }
    assert_eq(error, Some("invalid_json"))
  }
}
