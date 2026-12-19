///|
#derive(Eq, Debug)
enum TokenKind {
  Identifier(String)
  QuotedIdentifier(String)
  RawString(String)
  LiteralToken(Json)
  NumberToken(Int32)
  Dot
  Star
  CurrentToken
  LParen
  RParen
  LBracket
  RBracket
  FlattenToken
  LBrace
  RBrace
  Comma
  Colon
  PipeToken
  OrToken
  AndToken
  NotToken
  EqToken
  NeToken
  LtToken
  LeToken
  GtToken
  GeToken
  Question
  Ampersand
  Eof
}

///|
#derive(Eq, Debug)
struct Token {
  kind : TokenKind
  offset : Int32
}

///|
fn is_space(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn is_identifier_start(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'
}

///|
fn is_identifier_continue(c : Char) -> Bool {
  is_identifier_start(c) || is_digit(c)
}

///|
fn scan_index(chars : Array[Char], start : Int32) -> (Int32, Int32) {
  let negative = chars[start] == '-'
  let mut i = if negative { start + 1 } else { start }
  let last_digit = if negative { 8 } else { 7 }
  let bound = if negative { -2147483647 - 1 } else { -2147483647 }
  let mut value = 0
  while i < chars.length() && is_digit(chars[i]) {
    let digit = chars[i].to_int() - '0'.to_int()
    if value > -214748364 || (value == -214748364 && digit <= last_digit) {
      value = value * 10 - digit
    } else {
      value = bound
    }
    i += 1
  }
  (if negative { value } else { -value }, i)
}

///|
fn decode_json_string(
  raw : String,
  offset : Int32,
) -> String raise JmesPathError {
  let wrapped = "\"" + raw + "\""
  let parsed = parse_json_bounded(wrapped) catch {
    JmesPathError(d) =>
      if d.code == "limit_exceeded" {
        fail(d.code, offset, d.message)
      } else {
        fail("syntax", offset, "invalid quoted identifier escape")
      }
  }
  guard parsed is String(value) else {
    fail("syntax", offset, "invalid quoted identifier")
  }
  value
}

///|
fn ascii_space(unit : UInt16) -> Bool {
  unit == 32 || unit == 9 || unit == 13 || unit == 10
}

///|
fn ascii_digit(unit : UInt16) -> Bool {
  unit >= 48 && unit <= 57
}

///|
fn ascii_identifier_start(unit : UInt16) -> Bool {
  (unit >= 97 && unit <= 122) || (unit >= 65 && unit <= 90) || unit == 95
}

///|
fn ascii_identifier_continue(unit : UInt16) -> Bool {
  ascii_identifier_start(unit) || ascii_digit(unit)
}

///|
fn scan_index_ascii(source : String, start : Int32) -> (Int32, Int32) {
  let negative = source.unsafe_get(start) == 45
  let mut i = if negative { start + 1 } else { start }
  let last_digit = if negative { 8 } else { 7 }
  let bound = if negative { -2147483647 - 1 } else { -2147483647 }
  let mut value = 0
  while i < source.length() && ascii_digit(source.unsafe_get(i)) {
    let digit = source.unsafe_get(i).to_int() - 48
    if value > -214748364 || (value == -214748364 && digit <= last_digit) {
      value = value * 10 - digit
    } else {
      value = bound
    }
    i += 1
  }
  (if negative { value } else { -value }, i)
}

///|
fn raw_string_ascii(
  source : String,
  start : Int32,
) -> (String, Int32) raise JmesPathError {
  let length = source.length()
  let mut i = start + 1
  let b = StringBuilder()
  let mut closed = false
  while i < length {
    let unit = source.unsafe_get(i)
    if unit == 39 {
      closed = true
      i += 1
      break
    }
    if unit == 92 {
      let mut end = i
      while end < length && source.unsafe_get(end) == 92 {
        end += 1
      }
      let count = end - i
      if end < length && source.unsafe_get(end) == 39 && count % 2 == 1 {
        for j = 0; j < count - 1; j = j + 1 {
          b.write_char('\\')
        }
        b.write_char('\'')
        i = end + 1
      } else {
        for j = 0; j < count; j = j + 1 {
          b.write_char('\\')
        }
        i = end
      }
    } else {
      b.write_char(unit.unsafe_to_char())
      i += 1
    }
  }
  if !closed {
    fail("syntax", start, "unterminated raw string")
  }
  (b.to_string(), i)
}

///|
fn lex_ascii(
  source : String,
  char_count : Int32,
) -> Array[Token] raise JmesPathError {
  let tokens : Array[Token] = []
  let mut i = 0
  while i < char_count {
    let c = source.unsafe_get(i)
    if ascii_space(c) {
      i += 1
      continue
    }
    let start = i
    if ascii_identifier_start(c) {
      i += 1
      while i < char_count && ascii_identifier_continue(source.unsafe_get(i)) {
        i += 1
      }
      tokens.push({
        kind: Identifier(source.unsafe_substring(start~, end=i)),
        offset: start,
      })
      continue
    }
    if ascii_digit(c) ||
      (c == 45 && i + 1 < char_count && ascii_digit(source.unsafe_get(i + 1))) {
      let (value, end) = scan_index_ascii(source, start)
      tokens.push({ kind: NumberToken(value), offset: start, })
      i = end
      continue
    }
    match c {
      34 => {
        i += 1
        let content_start = i
        let mut escaped = false
        let mut has_escape = false
        let mut has_control = false
        while i < char_count {
          let unit = source.unsafe_get(i)
          if !escaped && unit == 34 {
            break
          }
          if !escaped && unit == 92 {
            escaped = true
            has_escape = true
          } else {
            escaped = false
          }
          if unit < 32 {
            has_control = true
          }
          i += 1
        }
        if i >= char_count {
          fail("syntax", start, "unterminated quoted identifier")
        }
        let raw = source.unsafe_substring(start=content_start, end=i)
        if has_escape || has_control || raw.length() > 8388608 {
          tokens.push({
            kind: QuotedIdentifier(decode_json_string(raw, start)),
            offset: start,
          })
        } else {
          tokens.push({ kind: QuotedIdentifier(raw), offset: start, })
        }
        i += 1
      }
      39 => {
        let content_start = i + 1
        let mut scan = content_start
        let mut has_backslash = false
        while scan < char_count {
          let unit = source.unsafe_get(scan)
          if unit == 39 {
            break
          }
          if unit == 92 {
            has_backslash = true
            break
          }
          scan += 1
        }
        if !has_backslash {
          if scan >= char_count {
            fail("syntax", start, "unterminated raw string")
          }
          tokens.push({
            kind: RawString(
              source.unsafe_substring(start=content_start, end=scan),
            ),
            offset: start,
          })
          i = scan + 1
        } else {
          let (value, end) = raw_string_ascii(source, start)
          tokens.push({ kind: RawString(value), offset: start, })
          i = end
        }
      }
      96 => {
        i += 1
        let content_start = i
        let mut closed = false
        let mut escaped = false
        let mut scan = i
        while scan < char_count {
          let unit = source.unsafe_get(scan)
          if unit == 96 {
            closed = true
            scan += 1
            break
          }
          if unit == 92 &&
            scan + 1 < char_count &&
            source.unsafe_get(scan + 1) == 96 {
            escaped = true
            scan += 2
          } else {
            scan += 1
          }
        }
        i = scan
        if !closed {
          fail("syntax", start, "unterminated JSON literal")
        }
        let raw = if escaped {
          let b = StringBuilder()
          let mut j = content_start
          while j < scan - 1 {
            if source.unsafe_get(j) == 92 &&
              j + 1 < scan - 1 &&
              source.unsafe_get(j + 1) == 96 {
              b.write_char('`')
              j += 2
            } else {
              b.write_char(source.unsafe_get(j).unsafe_to_char())
              j += 1
            }
          }
          b.to_string()
        } else {
          source.unsafe_substring(start=content_start, end=scan - 1)
        }
        let value = try {
          let value = parse_json_bounded(raw)
          check_json_size(value, false)
          value
        } catch {
          JmesPathError(d) =>
            if d.code == "invalid_json" {
              fail("syntax", start, "invalid JSON literal")
            } else {
              fail(d.code, start, d.message)
            }
        }
        tokens.push({ kind: LiteralToken(value), offset: start, })
      }
      46 => {
        tokens.push({ kind: Dot, offset: start, })
        i += 1
      }
      42 => {
        tokens.push({ kind: Star, offset: start, })
        i += 1
      }
      64 => {
        tokens.push({ kind: CurrentToken, offset: start, })
        i += 1
      }
      40 => {
        tokens.push({ kind: LParen, offset: start, })
        i += 1
      }
      41 => {
        tokens.push({ kind: RParen, offset: start, })
        i += 1
      }
      91 =>
        if i + 1 < char_count && source.unsafe_get(i + 1) == 93 {
          tokens.push({ kind: FlattenToken, offset: start, })
          i += 2
        } else {
          tokens.push({ kind: LBracket, offset: start, })
          i += 1
        }
      93 => {
        tokens.push({ kind: RBracket, offset: start, })
        i += 1
      }
      123 => {
        tokens.push({ kind: LBrace, offset: start, })
        i += 1
      }
      125 => {
        tokens.push({ kind: RBrace, offset: start, })
        i += 1
      }
      44 => {
        tokens.push({ kind: Comma, offset: start, })
        i += 1
      }
      58 => {
        tokens.push({ kind: Colon, offset: start, })
        i += 1
      }
      63 => {
        if i == 0 || source.unsafe_get(i - 1) != 91 {
          fail("syntax", start, "filter marker must immediately follow [")
        }
        tokens.push({ kind: Question, offset: start, })
        i += 1
      }
      38 =>
        if i + 1 < char_count && source.unsafe_get(i + 1) == 38 {
          tokens.push({ kind: AndToken, offset: start, })
          i += 2
        } else {
          tokens.push({ kind: Ampersand, offset: start, })
          i += 1
        }
      124 =>
        if i + 1 < char_count && source.unsafe_get(i + 1) == 124 {
          tokens.push({ kind: OrToken, offset: start, })
          i += 2
        } else {
          tokens.push({ kind: PipeToken, offset: start, })
          i += 1
        }
      33 =>
        if i + 1 < char_count && source.unsafe_get(i + 1) == 61 {
          tokens.push({ kind: NeToken, offset: start, })
          i += 2
        } else {
          tokens.push({ kind: NotToken, offset: start, })
          i += 1
        }
      61 =>
        if i + 1 < char_count && source.unsafe_get(i + 1) == 61 {
          tokens.push({ kind: EqToken, offset: start, })
          i += 2
        } else {
          fail("syntax", start, "expected ==")
        }
      60 =>
        if i + 1 < char_count && source.unsafe_get(i + 1) == 61 {
          tokens.push({ kind: LeToken, offset: start, })
          i += 2
        } else {
          tokens.push({ kind: LtToken, offset: start, })
          i += 1
        }
      62 =>
        if i + 1 < char_count && source.unsafe_get(i + 1) == 61 {
          tokens.push({ kind: GeToken, offset: start, })
          i += 2
        } else {
          tokens.push({ kind: GtToken, offset: start, })
          i += 1
        }
      _ => fail("syntax", start, "unexpected character")
    }
  }
  tokens.push({ kind: Eof, offset: char_count, })
  tokens
}

///|
fn lex(source : String, limits : Limits) -> Array[Token] raise JmesPathError {
  let length = source.length()
  if length <= limits.max_expression_chars {
    let mut ascii = true
    let mut i = 0
    while i < length {
      if source.unsafe_get(i) >= 128 {
        ascii = false
        break
      }
      i += 1
    }
    if ascii {
      return lex_ascii(source, length)
    }
  }
  lex_slow(source, limits)
}

///|
fn lex_slow(
  source : String,
  limits : Limits,
) -> Array[Token] raise JmesPathError {
  if source.length() > limits.max_expression_chars {
    let mut length = 0
    for _ in source {
      if length >= limits.max_expression_chars {
        fail("limit_exceeded", 0, "expression exceeds max_expression_chars")
      }
      length += 1
    }
  }
  let chars = source.to_array()
  let char_count = chars.length()
  let tokens : Array[Token] = []
  let mut i = 0
  while i < char_count {
    let c = chars[i]
    if is_space(c) {
      i += 1
      continue
    }
    let start = i
    if is_identifier_start(c) {
      i += 1
      while i < char_count && is_identifier_continue(chars.unsafe_get(i)) {
        i += 1
      }
      tokens.push({
        kind: Identifier(String::from_array(chars[start:i])),
        offset: start,
      })
      continue
    }
    if is_digit(c) ||
      (c == '-' && i + 1 < chars.length() && is_digit(chars[i + 1])) {
      let (value, end) = scan_index(chars, start)
      tokens.push({ kind: NumberToken(value), offset: start, })
      i = end
      continue
    }
    match c {
      '"' => {
        i += 1
        let content_start = i
        let mut escaped = false
        while i < chars.length() {
          if !escaped && chars[i] == '"' {
            break
          }
          if !escaped && chars[i] == '\\' {
            escaped = true
          } else {
            escaped = false
          }
          i += 1
        }
        if i >= chars.length() {
          fail("syntax", start, "unterminated quoted identifier")
        }
        let raw = String::from_array(chars[content_start:i])
        tokens.push({
          kind: QuotedIdentifier(decode_json_string(raw, start)),
          offset: start,
        })
        i += 1
      }
      '\'' => {
        i += 1
        let b = StringBuilder()
        let mut closed = false
        while i < chars.length() {
          if chars[i] == '\'' {
            closed = true
            i += 1
            break
          }
          if chars[i] == '\\' {
            let mut end = i
            while end < chars.length() && chars[end] == '\\' {
              end += 1
            }
            let count = end - i
            if end < chars.length() && chars[end] == '\'' && count % 2 == 1 {
              for j = 0; j < count - 1; j = j + 1 {
                b.write_char('\\')
              }
              b.write_char('\'')
              i = end + 1
            } else {
              for j = 0; j < count; j = j + 1 {
                b.write_char('\\')
              }
              i = end
            }
          } else {
            b.write_char(chars[i])
            i += 1
          }
        }
        if !closed {
          fail("syntax", start, "unterminated raw string")
        }
        tokens.push({ kind: RawString(b.to_string()), offset: start, })
      }
      '`' => {
        i += 1
        let content_start = i
        let mut closed = false
        let mut escaped = false
        let mut scan = i
        while scan < chars.length() {
          let scan_char = chars[scan]
          if scan_char == '`' {
            closed = true
            scan += 1
            break
          }
          if scan_char == '\\' &&
            scan + 1 < chars.length() &&
            chars[scan + 1] == '`' {
            escaped = true
            scan += 2
          } else {
            scan += 1
          }
        }
        i = scan
        if !closed {
          fail("syntax", start, "unterminated JSON literal")
        }
        let raw = if escaped {
          let b = StringBuilder()
          let mut j = content_start
          while j < scan - 1 {
            if chars[j] == '\\' && j + 1 < scan - 1 && chars[j + 1] == '`' {
              b.write_char('`')
              j += 2
            } else {
              b.write_char(chars[j])
              j += 1
            }
          }
          b.to_string()
        } else {
          String::from_array(chars[content_start:scan - 1])
        }
        let value = try {
          let value = parse_json_bounded(raw)
          check_json_size(value, false)
          value
        } catch {
          JmesPathError(d) =>
            if d.code == "invalid_json" {
              fail("syntax", start, "invalid JSON literal")
            } else {
              fail(d.code, start, d.message)
            }
        }
        tokens.push({ kind: LiteralToken(value), offset: start, })
      }
      '.' => {
        tokens.push({ kind: Dot, offset: start, })
        i += 1
      }
      '*' => {
        tokens.push({ kind: Star, offset: start, })
        i += 1
      }
      '@' => {
        tokens.push({ kind: CurrentToken, offset: start, })
        i += 1
      }
      '(' => {
        tokens.push({ kind: LParen, offset: start, })
        i += 1
      }
      ')' => {
        tokens.push({ kind: RParen, offset: start, })
        i += 1
      }
      '[' =>
        if i + 1 < chars.length() && chars[i + 1] == ']' {
          tokens.push({ kind: FlattenToken, offset: start, })
          i += 2
        } else {
          tokens.push({ kind: LBracket, offset: start, })
          i += 1
        }
      ']' => {
        tokens.push({ kind: RBracket, offset: start, })
        i += 1
      }
      '{' => {
        tokens.push({ kind: LBrace, offset: start, })
        i += 1
      }
      '}' => {
        tokens.push({ kind: RBrace, offset: start, })
        i += 1
      }
      ',' => {
        tokens.push({ kind: Comma, offset: start, })
        i += 1
      }
      ':' => {
        tokens.push({ kind: Colon, offset: start, })
        i += 1
      }
      '?' => {
        if i == 0 || chars[i - 1] != '[' {
          fail("syntax", start, "filter marker must immediately follow [")
        }
        tokens.push({ kind: Question, offset: start, })
        i += 1
      }
      '&' =>
        if i + 1 < chars.length() && chars[i + 1] == '&' {
          tokens.push({ kind: AndToken, offset: start, })
          i += 2
        } else {
          tokens.push({ kind: Ampersand, offset: start, })
          i += 1
        }
      '|' =>
        if i + 1 < chars.length() && chars[i + 1] == '|' {
          tokens.push({ kind: OrToken, offset: start, })
          i += 2
        } else {
          tokens.push({ kind: PipeToken, offset: start, })
          i += 1
        }
      '!' =>
        if i + 1 < chars.length() && chars[i + 1] == '=' {
          tokens.push({ kind: NeToken, offset: start, })
          i += 2
        } else {
          tokens.push({ kind: NotToken, offset: start, })
          i += 1
        }
      '=' =>
        if i + 1 < chars.length() && chars[i + 1] == '=' {
          tokens.push({ kind: EqToken, offset: start, })
          i += 2
        } else {
          fail("syntax", start, "expected ==")
        }
      '<' =>
        if i + 1 < chars.length() && chars[i + 1] == '=' {
          tokens.push({ kind: LeToken, offset: start, })
          i += 2
        } else {
          tokens.push({ kind: LtToken, offset: start, })
          i += 1
        }
      '>' =>
        if i + 1 < chars.length() && chars[i + 1] == '=' {
          tokens.push({ kind: GeToken, offset: start, })
          i += 2
        } else {
          tokens.push({ kind: GtToken, offset: start, })
          i += 1
        }
      _ => fail("syntax", start, "unexpected character")
    }
  }
  tokens.push({ kind: Eof, offset: chars.length(), })
  tokens
}

///|
pub extend Token with Eq::{equal, not_equal}

///|
pub extend Token with @debug.Debug::{to_repr}

///|
pub extend TokenKind with Eq::{equal, not_equal}

///|
pub extend TokenKind with @debug.Debug::{to_repr}
