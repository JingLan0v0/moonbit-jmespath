///|
test "lexer recognizes identifiers, operators, literals, and raw strings" {
  let tokens = lex("items[?price >= `10`].name || 'none'", default_limits())
  assert_eq(tokens.length(), 12)
  assert_true(tokens[0].kind is Identifier("items"))
  assert_true(tokens[3].kind is Identifier("price"))
  assert_true(tokens[4].kind is GeToken)
  assert_true(tokens[5].kind is LiteralToken(Number(10.0, ..)))
  assert_true(tokens[10].kind is RawString("none"))
}

///|
test "lexer rejects malformed input with an offset" {
  let error = try {
    lex("foo = bar", default_limits()) |> ignore
    None
  } catch {
    JmesPathError(d) => Some(d)
  }
  assert_eq(error, Some({ code: "syntax", offset: 4, message: "expected ==", }))
}

///|
test "expression length limits count source characters before decoding escapes" {
  for
    (source, max_chars) in [
      ("'abcd'", 6),
      ("'月😀😀x'", 6),
      ("\"😀\\u0020\"", 9),
    ] {
    let limits = { ..default_limits(), max_expression_chars: max_chars, }
    let tokens = lex(source, limits)
    assert_eq(tokens.last().unwrap().offset, limits.max_expression_chars)
    let rejected = try {
      lex(source + " ", limits) |> ignore
      None
    } catch {
      JmesPathError(d) => Some((d.code, d.offset))
    }
    assert_eq(rejected, Some(("limit_exceeded", 0)))
  }
}

///|
test "integer indexes saturate without wrapping and consume all digits" {
  for
    (text, expected) in [
      ("2147483646", 2147483646),
      ("2147483648", 2147483647),
      ("-2147483647", -2147483647),
      ("-2147483648", -2147483647 - 1),
      ("-21474836490", -2147483647 - 1),
      ("0".repeat(8000) + "2", 2),
      ("9".repeat(8000), 2147483647),
    ] {
    match parse("items[" + text + "]", default_limits()) {
      Index(Field("items"), value) => assert_eq(value, expected)
      _ => assert_true(false)
    }
  }
}

///|
test "filter opener rejects separated markers in every expression context" {
  for whitespace in [" ", "\t", "\r", "\n"] {
    for prefix in ["", "@", "(", "map(&", "foo | ", "{x:", "'月😀' | "] {
      let expression = prefix + "[" + whitespace + "?@]"
      let diagnostic = try {
        lex(expression, default_limits()) |> ignore
        None
      } catch {
        JmesPathError(d) => Some(d)
      }
      assert_true(diagnostic is Some(_))
      let d = diagnostic.unwrap()
      assert_eq(d.code, "syntax")
      assert_eq(d.offset, prefix.iter().count() + 2)
    }
  }
}

///|
test "filter spacing preserves literal content and valid adjacent markers" {
  for source in ["[? @ ]", "@ [? @ ]", "map(&[? @ ], @)"] {
    parse(source, default_limits()) |> ignore
  }
  for source in ["'[ ?@]'", "\"[ ?@]\"", "`\"[ ?@]\"`"] {
    lex(source, default_limits()) |> ignore
  }
}

///|
test "flatten is one token only when brackets are adjacent" {
  let adjacent = lex("@ []", default_limits())
  assert_true(adjacent[1].kind is FlattenToken)
  assert_eq(adjacent[1].offset, 2)
  for space in [" ", "\t", "\r", "\n", " \r\n "] {
    let separated = lex("[" + space + "]", default_limits())
    assert_true(separated[0].kind is LBracket)
    assert_true(separated[1].kind is RBracket)
  }
}

///|
fn lex_error(source : String) -> Diagnostic? {
  try {
    lex(source, default_limits()) |> ignore
    None
  } catch {
    JmesPathError(d) => Some(d)
  }
}

///|
test "ascii fast path decodes quoted escapes and rejects controls" {
  let plain = lex("\"plain\"", default_limits())
  assert_true(plain[0].kind is QuotedIdentifier("plain"))
  let escaped = lex("\"a\\nb\\\"c\"", default_limits())
  assert_true(escaped[0].kind is QuotedIdentifier("a\nb\"c"))
  let control = StringBuilder()
  control.write_char('x')
  control.write_char('.')
  control.write_char('"')
  control.write_char('a')
  let control_code = 1
  control.write_char(control_code.unsafe_to_char())
  control.write_char('b')
  control.write_char('"')
  assert_eq(
    lex_error(control.to_string()),
    Some({
      code: "syntax",
      offset: 2,
      message: "invalid quoted identifier escape",
    }),
  )
}

///|
test "ascii raw strings preserve backslash boundaries" {
  let bs = "\\"
  for
    (source, expected) in [
      ("'plain'", "plain"),
      ("'a" + bs + "'b'", "a'b"),
      ("'a" + bs + bs + "'", "a" + bs + bs),
      ("'a" + bs + bs + bs + "'b'", "a" + bs + bs + "'b"),
      ("''", ""),
    ] {
    let tokens = lex(source, default_limits())
    assert_eq(tokens[0].kind, RawString(expected))
  }
}

///|
test "ascii JSON literals preserve direct and escaped content" {
  let direct = lex("`{\"a\":[1,2]}`", default_limits())
  assert_true(direct[0].kind is LiteralToken(_))
  let escaped = lex("`\"a\\`b\"`", default_limits())
  assert_true(escaped[0].kind is LiteralToken(String("a`b")))
}

///|
test "ascii and non-ascii lexer paths report the same diagnostics" {
  for
    (ascii, non_ascii) in [
      ("\"a\" = bar", "\"月\" = bar"),
      ("'a' ?", "'月' ?"),
      ("\"a\\q\"", "\"月\\q\""),
      ("\"a\"~", "\"月\"~"),
    ] {
    assert_eq(lex_error(ascii), lex_error(non_ascii))
  }
}

///|
test "ascii number scanning saturates at integer bounds" {
  for
    (text, expected) in [
      ("2147483648", 2147483647),
      ("-2147483648", -2147483647 - 1),
      ("-2147483649", -2147483647 - 1),
      ("9".repeat(8000), 2147483647),
      ("-" + "9".repeat(8000), -2147483647 - 1),
    ] {
    let tokens = lex(text, default_limits())
    assert_eq(tokens[0].kind, NumberToken(expected))
  }
}

///|
test "ascii fast path matches slow token stream" {
  for
    source in [
      "items[?price >= `10`].name || 'none'", "\"plain\"", "\"a\\nb\\\"c\"", "'a\\'b'",
      "`{\"a\":1}`", "`\"a\\`b\"`", "@[?bar == null]",
    ] {
    assert_eq(lex(source, default_limits()), lex_slow(source, default_limits()))
  }
}

///|
test "quoted identifier source limit stays compatible at 8 Mi boundary" {
  let exact_body = "a".repeat(8388608)
  let exact = "\"" + exact_body + "\""
  let exact_limits = {
    ..default_limits(),
    max_expression_chars: exact.length(),
  }
  compile(exact, limits=exact_limits) |> ignore
  let exact_prefixed = "x." + exact
  let exact_prefixed_limits = {
    ..default_limits(),
    max_expression_chars: exact_prefixed.length(),
  }
  compile(exact_prefixed, limits=exact_prefixed_limits) |> ignore
  let over = "\"" + exact_body + "a\""
  let over_limits = { ..default_limits(), max_expression_chars: over.length(), }
  let diagnostic = try {
    compile(over, limits=over_limits) |> ignore
    None
  } catch {
    JmesPathError(d) => Some(d)
  }
  assert_eq(
    diagnostic,
    Some({
      code: "limit_exceeded",
      offset: 0,
      message: "JSON string token exceeds 8 Mi source units",
    }),
  )
  let prefixed = "x." + over
  let prefixed_limits = {
    ..default_limits(),
    max_expression_chars: prefixed.length(),
  }
  let prefixed_diagnostic = try {
    compile(prefixed, limits=prefixed_limits) |> ignore
    None
  } catch {
    JmesPathError(d) => Some(d)
  }
  assert_eq(
    prefixed_diagnostic,
    Some({
      code: "limit_exceeded",
      offset: 2,
      message: "JSON string token exceeds 8 Mi source units",
    }),
  )
}
