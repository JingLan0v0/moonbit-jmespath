///|
// Constant-extra-space lexical preflight, not a second JSON parser. Count keys and
// values alike, including duplicate keys that the parser would later discard.
// Keep string escape state so punctuation inside strings cannot affect depth.
fn preflight_json_text(text : String) -> Bool raise JmesPathError {
  if text.length() > 16777216 {
    fail("limit_exceeded", 0, "JSON text exceeds 16 Mi UTF-16 units")
  }
  let mut quoted = false
  let mut escaped = false
  let mut atom = false
  let mut depth = 0
  let mut tokens = 0
  let mut units = 0
  let mut number_start = -1
  let mut needs_normalization = false
  for i in 0..<text.length() {
    let unit = text[i]
    if quoted {
      if !escaped && unit == 34 {
        quoted = false
        continue
      }
      units += 1
      if units > 8388608 {
        fail("limit_exceeded", 0, "JSON string token exceeds 8 Mi source units")
      }
      if escaped {
        escaped = false
      } else if unit == 92 {
        escaped = true
      }
      continue
    }
    if number_space(unit) || unit == 44 || unit == 58 {
      atom = false
      number_start = -1
      continue
    }
    if unit == 93 || unit == 125 {
      depth -= 1
      atom = false
      number_start = -1
      // Leave exact grammar diagnostics to the parser, but do not allow an
      // invalid closing prefix to offset excessive later nesting.
      if depth < 0 {
        fail("invalid_json", 0, "unmatched JSON closing delimiter")
      }
      continue
    }
    if unit == 34 || unit == 91 || unit == 123 || !atom {
      tokens += 1
      if tokens > 1000000 {
        fail("limit_exceeded", 0, "JSON text exceeds 1000000 lexical tokens")
      }
    }
    if unit == 34 {
      number_start = -1
      quoted = true
      escaped = false
      units = 0
      atom = false
    } else if unit == 91 || unit == 123 {
      number_start = -1
      depth += 1
      if depth > 1024 {
        fail("limit_exceeded", 0, "JSON text exceeds nesting 1024")
      }
      atom = false
    } else {
      if !atom && !needs_normalization && (unit == 45 || number_digit(unit)) {
        number_start = i
      }
      if number_start >= 0 && i - number_start == 1023 {
        needs_normalization = true
        number_start = -1
      }
      atom = true
    }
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
