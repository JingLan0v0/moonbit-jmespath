///|
fn normalize_long_number(text : String) -> String? {
  let n = text.length()
  if n < 1024 {
    return Some(text)
  }
  let mut start = 0
  let mut end = n
  while start < end {
    let unit = text.unsafe_get(start)
    if unit != 32 && unit != 9 && unit != 10 && unit != 13 {
      break
    }
    start += 1
  }
  while end > start {
    let unit = text.unsafe_get(end - 1)
    if unit != 32 && unit != 9 && unit != 10 && unit != 13 {
      break
    }
    end -= 1
  }
  if end - start < 1024 {
    return Some(text)
  }
  let mut i = start
  let negative = i < end && text.unsafe_get(i) == 45
  if negative {
    i += 1
  }
  let coefficient_start = i
  guard i < end else { return None }
  let mut first = -1
  let mut last = -1
  let mut leading_zeros = 0
  if text.unsafe_get(i) == 48 {
    leading_zeros += 1
    i += 1
    if i < end && text.unsafe_get(i) >= 48 && text.unsafe_get(i) <= 57 {
      return None
    }
  } else {
    guard text.unsafe_get(i) >= 49 && text.unsafe_get(i) <= 57 else {
      return None
    }
    first = i
    while i < end {
      let unit = text.unsafe_get(i)
      if unit < 48 || unit > 57 {
        break
      }
      if unit != 48 {
        last = i
      }
      i += 1
    }
  }
  let integer_end = i
  if i < end && text.unsafe_get(i) == 46 {
    i += 1
    let fraction_start = i
    while i < end {
      let unit = text.unsafe_get(i)
      if unit < 48 || unit > 57 {
        break
      }
      if unit != 48 {
        if first < 0 {
          first = i
        }
        last = i
      } else if first < 0 {
        leading_zeros += 1
      }
      i += 1
    }
    guard i > fraction_start else { return None }
  }
  let mut exponent = 0L
  if i < end && (text.unsafe_get(i) == 101 || text.unsafe_get(i) == 69) {
    i += 1
    let mut exponent_negative = false
    if i < end && (text.unsafe_get(i) == 43 || text.unsafe_get(i) == 45) {
      exponent_negative = text.unsafe_get(i) == 45
      i += 1
    }
    let exponent_start = i
    let cap = n.to_int64() + 400L
    while i < end {
      let unit = text.unsafe_get(i)
      if unit < 48 || unit > 57 {
        break
      }
      if exponent < cap {
        exponent = exponent * 10L + unit.to_int64() - 48L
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
  let sign = if negative { "-" } else { "" }
  if first < 0 {
    return Some(sign + "0")
  }
  let order = exponent +
    (integer_end - coefficient_start).to_int64() -
    leading_zeros.to_int64() -
    1L
  if order >= 309L {
    return Some(sign + "1e309")
  }
  if order <= -325L {
    return Some(sign + "0")
  }
  let output = StringBuilder(size_hint=text.length())
  output.write_string(sign)
  output.write_stringview(text[first:first + 1])
  if last > first {
    output.write_char('.')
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
fn normalize_json_numbers(text : String) -> String {
  let n = text.length()
  if n < 1024 {
    return text
  }
  let mut quoted = false
  let mut escaped = false
  let mut i = 0
  let mut copied = 0
  let mut output : StringBuilder? = None
  while i < n {
    let unit = text.unsafe_get(i)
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
    } else if (unit == 32 || unit == 9 || unit == 10 || unit == 13) ||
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
        let c = text.unsafe_get(i)
        if (c == 32 || c == 9 || c == 10 || c == 13) ||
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
      if i - start >= 1024 && (unit == 45 || (unit >= 48 && unit <= 57)) {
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
