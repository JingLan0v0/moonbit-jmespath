///|
// Normalize only long numeric tokens. Short inputs retain the core parser's
// representation behavior (including integers outside the safe integer range).
// This works around fixed exponent caps in the pinned core JSON/strconv paths.
// Every significant digit is retained: rounding is still done by the core
// binary64 converter, after exact decimal-point/exponent cancellation.
fn normalize_long_number(text : String) -> String? {
  let n = text.length()
  let mut start = 0
  let mut end = n
  while start < end && number_space(text[start]) {
    start += 1
  }
  while end > start && number_space(text[end - 1]) {
    end -= 1
  }
  // Whitespace does not make an ordinary short integer a long numeric token.
  if end - start < 1024 {
    return Some(text)
  }
  let mut i = start
  let negative = i < end && text[i] == 45
  if negative {
    i += 1
  }
  let coefficient_start = i
  guard i < end else { return None }
  // Validate the complete JSON number before considering its magnitude.
  if text[i] == 48 {
    i += 1
    if i < end && number_digit(text[i]) {
      return None
    }
  } else {
    guard text[i] >= 49 && text[i] <= 57 else { return None }
    while i < end && number_digit(text[i]) {
      i += 1
    }
  }
  let integer_end = i
  if i < end && text[i] == 46 {
    i += 1
    let fraction_start = i
    while i < end && number_digit(text[i]) {
      i += 1
    }
    guard i > fraction_start else { return None }
  }
  let coefficient_end = i
  let mut exponent = 0L
  if i < end && (text[i] == 101 || text[i] == 69) {
    i += 1
    let mut exponent_negative = false
    if i < end && (text[i] == 43 || text[i] == 45) {
      exponent_negative = text[i] == 45
      i += 1
    }
    let exponent_start = i
    // The cap includes the entire token length, so cancellation with even
    // the longest possible coefficient cannot bring a saturated value back
    // into the binary64 range. Int64 arithmetic prevents counter wraparound.
    let cap = n.to_int64() + 400L
    while i < end && number_digit(text[i]) {
      if exponent < cap {
        exponent = exponent * 10L + (text[i].to_int() - 48).to_int64()
        if exponent > cap {
          exponent = cap
        }
      }
      i += 1
    }
    guard i > exponent_start else { return None }
    if exponent_negative {
      exponent = -exponent
    }
  }
  guard i == end else { return None }
  let mut first = -1
  let mut last = -1
  let mut leading_zeros = 0
  for j in coefficient_start..<coefficient_end {
    if text[j] != 46 {
      if text[j] != 48 {
        if first < 0 {
          first = j
        }
        last = j
      } else if first < 0 {
        leading_zeros += 1
      }
    }
  }
  let sign = if negative { "-" } else { "" }
  if first < 0 {
    return Some(sign + "0")
  }
  let order = exponent +
    (integer_end - coefficient_start).to_int64() -
    leading_zeros.to_int64() -
    1L
  // These ranges are strictly outside the rounding boundary. Keep order
  // -324 and 308 for the exact converter, including halfway/subnormal cases.
  if order >= 309L {
    return Some(sign + "1e309")
  }
  if order <= -325L {
    return Some(sign + "0")
  }
  let output = StringBuilder()
  output.write_string(sign)
  output.write_stringview(text[first:first + 1])
  if last > first {
    output.write_char('.')
    // Grammar validation guarantees at most one decimal point. Copy the
    // contiguous significant digits on either side instead of allocating
    // a StringView and extending the JS string for every individual digit.
    if first < integer_end && integer_end < last {
      output.write_stringview(text[first + 1:integer_end])
      output.write_stringview(text[integer_end + 1:last + 1])
    } else {
      output.write_stringview(text[first + 1:last + 1])
    }
  }
  output.write_char('e')
  output.write_string(order.to_string())
  Some(output.to_string())
}

///|
fn number_digit(unit : UInt16) -> Bool {
  unit >= 48 && unit <= 57
}

///|
fn number_space(unit : UInt16) -> Bool {
  unit == 32 || unit == 9 || unit == 10 || unit == 13
}

///|
// The caller has already paid to scan to_number's inclusive whitelist prefix.
fn parse_number_text(text : String) -> Json? {
  let source = if text.length() >= 1024 {
    match normalize_long_number(text) {
      Some(normalized) => normalized
      None => return None
    }
  } else {
    text
  }
  let parsed = @json.parse(source) catch { _ => return None }
  if parsed is Number(_, ..) {
    Some(parsed)
  } else {
    None
  }
}

///|
// Called only after the original text's allocation/token preflight. Ignore
// quoted strings and rewrite only complete, valid long number atoms. Invalid
// atoms remain unchanged, so the JSON parser still rejects their grammar.
// Allocate a replacement document lazily, only if a numeric token changes.
fn normalize_json_numbers(text : String) -> String {
  if text.length() < 1024 {
    return text
  }
  let n = text.length()
  let mut quoted = false
  let mut escaped = false
  let mut i = 0
  let mut copied = 0
  let mut output : StringBuilder? = None
  while i < n {
    let unit = text[i]
    if quoted {
      if escaped {
        escaped = false
      } else if unit == 92 {
        escaped = true
      } else if unit == 34 {
        quoted = false
      }
      i += 1
    } else if unit == 34 {
      quoted = true
      i += 1
    } else if number_space(unit) ||
      unit == 44 ||
      unit == 58 ||
      unit == 91 ||
      unit == 93 ||
      unit == 123 ||
      unit == 125 {
      i += 1
    } else {
      let start = i
      while i < n {
        let c = text[i]
        if number_space(c) ||
          c == 34 ||
          c == 44 ||
          c == 58 ||
          c == 91 ||
          c == 93 ||
          c == 123 ||
          c == 125 {
          break
        }
        i += 1
      }
      if i - start >= 1024 && (unit == 45 || number_digit(unit)) {
        let atom = text[start:i].to_owned()
        if normalize_long_number(atom) is Some(normalized) && normalized != atom {
          let builder = match output {
            Some(builder) => builder
            None => {
              let builder = StringBuilder()
              output = Some(builder)
              builder
            }
          }
          builder.write_stringview(text[copied:start])
          builder.write_string(normalized)
          copied = i
        }
      }
    }
  }
  match output {
    Some(builder) => {
      builder.write_stringview(text[copied:n])
      builder.to_string()
    }
    None => text
  }
}
