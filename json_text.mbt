///|
fn preflight_json_text(text : String) -> Bool raise JmesPathError {
  let length = text.length()
  if length > 16777216 {
    fail("limit_exceeded", 0, "JSON text exceeds 16 Mi UTF-16 units")
  }
  let mut atom = false
  let mut depth = 0
  let mut tokens = 0
  let mut number_start = -1
  let mut needs_normalization = false
  let mut i = 0
  scan~: while i < length {
    let unit = text[i]
    if !atom &&
      !needs_normalization &&
      (unit == 45 || (unit >= 48 && unit <= 57)) {
      tokens += 1
      if tokens > 1000000 {
        fail("limit_exceeded", 0, "JSON text exceeds 1000000 lexical tokens")
      }
      let token_start = i
      let mut j = i + 1
      while j < length {
        let following = text[j]
        if following >= 48 && following <= 57 {
          j += 1
          continue
        }
        if following == 32 ||
          following == 9 ||
          following == 10 ||
          following == 13 ||
          following == 44 ||
          following == 58 ||
          following == 91 ||
          following == 93 ||
          following == 123 ||
          following == 125 ||
          following == 34 {
          break
        }
        j += 1
      }
      if j - token_start >= 1024 {
        needs_normalization = true
      }
      number_start = -1
      atom = true
      i = j
      continue scan~
    }
    if unit == 34 {
      tokens += 1
      if tokens > 1000000 {
        fail("limit_exceeded", 0, "JSON text exceeds 1000000 lexical tokens")
      }
      number_start = -1
      atom = false
      let start = i + 1
      let prefix_end = length.min(start + 32)
      let mut j = start
      while j < prefix_end {
        let unit = text.unsafe_get(j)
        if unit == 34 {
          i = j + 1
          continue scan~
        }
        if unit == 92 {
          break
        }
        j += 1
      }
      let end = length.min(start + 8388609)
      if j == start + 32 && end - j >= 64 {
        let window = text.unsafe_view(start=j, end~)
        if window.find("\"") is Some(offset) &&
          text.unsafe_get(j + offset - 1) != 92 {
          i = j + offset + 1
          continue scan~
        }
      }
      while j < end {
        let unit = text.unsafe_get(j)
        if unit == 34 {
          break
        }
        j += if unit == 92 && j + 1 < length { 2 } else { 1 }
      }
      if j - start > 8388608 {
        fail("limit_exceeded", 0, "JSON string token exceeds 8 Mi source units")
      }
      i = j + 1
      continue scan~
    }
    if unit == 32 ||
      unit == 9 ||
      unit == 10 ||
      unit == 13 ||
      unit == 44 ||
      unit == 58 {
      atom = false
      number_start = -1
      i += 1
      continue scan~
    }
    if unit == 93 || unit == 125 {
      depth -= 1
      atom = false
      number_start = -1
      if depth < 0 {
        fail("invalid_json", 0, "unmatched JSON closing delimiter")
      }
      i += 1
      continue scan~
    }
    if unit == 91 || unit == 123 || !atom {
      tokens += 1
      if tokens > 1000000 {
        fail("limit_exceeded", 0, "JSON text exceeds 1000000 lexical tokens")
      }
    }
    if unit == 91 || unit == 123 {
      number_start = -1
      depth += 1
      if depth > 1024 {
        fail("limit_exceeded", 0, "JSON text exceeds nesting 1024")
      }
      atom = false
    } else {
      if !atom &&
        !needs_normalization &&
        (unit == 45 || (unit >= 48 && unit <= 57)) {
        number_start = i
      }
      if number_start >= 0 && i - number_start == 1023 {
        needs_normalization = true
        number_start = -1
      }
      atom = true
    }
    i += 1
  }
  needs_normalization
}

///|
/// Preflight text allocation budgets, then parse JSON. This does not impose
/// per-query JSON shape limits; batch callers retain independent item checks.
pub fn parse_json_bounded(text : String) -> Json raise JmesPathError {
  let source = if preflight_json_text(text) {
    normalize_json_numbers(text)
  } else {
    text
  }
  @json.parse(source) catch {
    @json.DepthLimitExceeded =>
      fail("limit_exceeded", 0, "JSON nesting exceeds parser limit")
    _ => fail("invalid_json", 0, "input is not valid JSON")
  }
}
