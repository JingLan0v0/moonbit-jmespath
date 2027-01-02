///|
priv struct JsonArrayCursor {
  items : Array[Json]
  size : Int32
  mut index : Int32
}

///|
priv enum JsonFrame {
  Items(JsonArrayCursor)
  Members(Iter[(String, Json)])
  EndObject
}

///|
priv struct JsonBudget {
  mut nodes : Int32
  mut units : Int32
}

///|
fn JsonBudget::add(
  self : JsonBudget,
  count : Int32,
) -> Unit raise JmesPathError {
  if count > 16777216 - self.units {
    fail("limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units")
  }
  self.units += count
}

///|
fn JsonBudget::string(
  self : JsonBudget,
  text : String,
) -> Unit raise JmesPathError {
  let length = text.length()
  let remaining = 16777216 - self.units
  if length > remaining {
    fail("limit_exceeded", 0, "JSON string exceeds size budget")
  }
  if length + 2 > remaining {
    fail("limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units")
  }
  let reserve = remaining - length - 2
  let mut extra = 0
  for i in 0..<length {
    let unit = text.unsafe_get(i)
    if unit < 0x20 {
      extra += 5
      if extra > reserve {
        fail(
          "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
        )
      }
    } else if unit == 0x22 || unit == 0x2F || unit == 0x5C {
      extra += 1
      if extra > reserve {
        fail(
          "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
        )
      }
    }
  }
  let added = length + 2 + extra
  self.units += added
}

///|
fn JsonBudget::key(self : JsonBudget, key : String) -> Unit raise JmesPathError {
  let length = key.length()
  let remaining = 16777216 - self.units
  if length > remaining {
    fail("limit_exceeded", 0, "JSON string exceeds size budget")
  }
  if length + 2 > remaining {
    fail("limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units")
  }
  if length + 5 > remaining {
    fail("limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units")
  }
  let reserve = remaining - length - 5
  let mut extra = 0
  for i in 0..<length {
    let unit = key.unsafe_get(i)
    if unit == 0x22 || unit == 0x2F || unit == 0x5C {
      extra += 1
    } else if unit < 0x20 {
      extra += 5
    }
  }
  let added = length + 5 + extra
  if extra > reserve {
    fail("limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units")
  }
  self.units += added
}

///|
fn short_decimal_value(text : String, length : Int32) -> Double? {
  if length == 0 || length > 15 {
    return None
  }
  if length <= 9 {
    let mut index = 0
    let mut is_negative = false
    if text.unsafe_get(0) == 45 {
      is_negative = true
      index = 1
    }
    if index >= length {
      return None
    }
    let leading = text.unsafe_get(index)
    if leading < 48 || leading > 57 {
      return None
    }
    if leading == 48 && index + 1 < length {
      let next = text.unsafe_get(index + 1)
      if next >= 48 && next <= 57 {
        return None
      }
    }
    let mut dot_seen = false
    let mut digit_count = 0
    let mut decimal_places = 0
    let mut small_mantissa = 0
    while index < length {
      let unit = text.unsafe_get(index)
      if unit >= 48 && unit <= 57 {
        digit_count += 1
        small_mantissa = small_mantissa * 10 + (unit - 48).to_int()
        if dot_seen {
          decimal_places += 1
        }
      } else if unit == 46 && !dot_seen {
        dot_seen = true
      } else {
        return None
      }
      index += 1
    }
    if digit_count == 0 || (dot_seen && decimal_places == 0) {
      return None
    }
    let mut small_value = small_mantissa.to_double()
    if decimal_places > 0 {
      let mut small_scale = 1
      let mut k = 0
      while k < decimal_places {
        small_scale *= 10
        k += 1
      }
      small_value = small_value / small_scale.to_double()
    }
    if is_negative {
      small_value = -small_value
    }
    return Some(small_value)
  }
  let mut i = 0
  let mut negative = false
  if text.unsafe_get(0) == 45 {
    negative = true
    i = 1
  }
  if i >= length {
    return None
  }
  let first = text.unsafe_get(i)
  if first < 48 || first > 57 {
    return None
  }
  if first == 48 && i + 1 < length {
    let next = text.unsafe_get(i + 1)
    if next >= 48 && next <= 57 {
      return None
    }
  }
  let mut seen_dot = false
  let mut digits = 0
  let mut fraction = 0
  let mut value = 0.0
  while i < length {
    let unit = text.unsafe_get(i)
    if unit >= 48 && unit <= 57 {
      digits += 1
      value = value * 10.0 + (unit - 48).to_int().to_double()
      if seen_dot {
        fraction += 1
      }
    } else if unit == 46 && !seen_dot {
      seen_dot = true
    } else {
      return None
    }
    i += 1
  }
  if digits == 0 || (seen_dot && fraction == 0) {
    return None
  }
  if fraction > 0 {
    let mut scale = 1.0
    let mut k = 0
    while k < fraction {
      scale *= 10.0
      k += 1
    }
    value = value / scale
  }
  if negative {
    value = -value
  }
  Some(value)
}

///|
fn short_integer_value(text : String, length : Int32) -> Double? {
  if length < 16 || length > 18 {
    return None
  }
  let mut i = 0
  let mut negative = false
  if text.unsafe_get(0) == 45 {
    negative = true
    i = 1
  }
  if i >= length {
    return None
  }
  let first = text.unsafe_get(i)
  if first < 48 || first > 57 {
    return None
  }
  if first == 48 && i + 1 < length {
    return None
  }
  let mut digits = 0L
  while i + 7 < length {
    let unit = text.unsafe_get(i)
    if unit < 48 || unit > 57 {
      return None
    }
    let mut chunk = unit.to_int() - 48
    let next = text.unsafe_get(i + 1)
    if next < 48 || next > 57 {
      return None
    }
    chunk = chunk * 10 + next.to_int() - 48
    let third = text.unsafe_get(i + 2)
    if third < 48 || third > 57 {
      return None
    }
    chunk = chunk * 10 + third.to_int() - 48
    let fourth = text.unsafe_get(i + 3)
    if fourth < 48 || fourth > 57 {
      return None
    }
    chunk = chunk * 10 + fourth.to_int() - 48
    let fifth = text.unsafe_get(i + 4)
    if fifth < 48 || fifth > 57 {
      return None
    }
    chunk = chunk * 10 + fifth.to_int() - 48
    let sixth = text.unsafe_get(i + 5)
    if sixth < 48 || sixth > 57 {
      return None
    }
    chunk = chunk * 10 + sixth.to_int() - 48
    let seventh = text.unsafe_get(i + 6)
    if seventh < 48 || seventh > 57 {
      return None
    }
    chunk = chunk * 10 + seventh.to_int() - 48
    let eighth = text.unsafe_get(i + 7)
    if eighth < 48 || eighth > 57 {
      return None
    }
    chunk = chunk * 10 + eighth.to_int() - 48
    digits = digits * 100000000L + chunk.to_int64()
    i += 8
  }
  let mut tail = 0
  let mut scale = 1
  while i < length {
    let unit = text.unsafe_get(i)
    if unit < 48 || unit > 57 {
      return None
    }
    tail = tail * 10 + unit.to_int() - 48
    scale *= 10
    i += 1
  }
  digits = digits * scale.to_int64() + tail.to_int64()
  let value = digits.to_double()
  Some(if negative { -value } else { value })
}

///|
fn validate_number_repr(
  number : Double,
  text : String,
) -> Unit raise JmesPathError {
  let length = text.length()
  if length > 15 && short_integer_value(text, length) is Some(value) {
    if value == number {
      return
    }
    fail("invalid_value", 0, "numeric representation disagrees with value")
  }
  if short_decimal_value(text, length) is Some(value) {
    if value == number {
      return
    }
    fail("invalid_value", 0, "numeric representation disagrees with value")
  }
  if length <= 24 && number.to_string() == text {
    return
  }
  let mut i = 0
  while i < length {
    let unit = text.unsafe_get(i)
    if !((unit >= 48 && unit <= 57) ||
      unit == 45 ||
      unit == 43 ||
      unit == 46 ||
      unit == 101 ||
      unit == 69) {
      fail("invalid_value", 0, "invalid numeric representation")
    }
    i += 1
  }
  guard parse_number_text(text) is Some(Number(value, ..)) && value == number else {
    fail("invalid_value", 0, "numeric representation disagrees with value")
  }
}

///|
fn JsonBudget::scalar_prefix(self : JsonBudget, items : Array[Json]) -> Int32 {
  let mut index = 0
  let count = items.length()
  let limit = count.min(1000000 - self.nodes).min((16777216 - self.units) / 33)
  while index < limit {
    if items.unsafe_get(index) is Number(number, repr=None) &&
      number.is_finite() {
      index += 1
    } else {
      break
    }
  }
  self.nodes += index
  self.units += index * 33
  let rest = count.min(1000000 - self.nodes)
  let remaining = 16777216 - self.units
  let mut added_nodes = 0
  let mut added_units = 0
  while index < rest {
    let cost = match items.unsafe_get(index) {
      Number(number, repr=None) => if number.is_finite() { 33 } else { break }
      Null | True | False => 6
      _ => break
    }
    if cost > remaining - added_units {
      break
    }
    added_nodes += 1
    added_units += cost
    index += 1
  }
  self.nodes += added_nodes
  self.units += added_units
  index
}

///|
fn measure_json_entry(
  key : String,
  item : Json,
  pretty : Bool,
  depth : Int32,
  budget : JsonBudget,
) -> Unit raise JmesPathError {
  budget.key(key)
  if !pretty && depth < 256 {
    match item {
      String(text) => {
        if budget.nodes >= 1000000 {
          fail("limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes")
        }
        budget.nodes += 1
        let length = text.length()
        let remaining = 16777216 - budget.units
        if length > remaining {
          fail("limit_exceeded", 0, "JSON string exceeds size budget")
        }
        if length + 2 > remaining {
          fail(
            "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
          )
        }
        let reserve = remaining - length - 2
        let mut extra = 0
        let mut i = 0
        while i + 16 <= length {
          let a = text.unsafe_get(i)
          if a < 0x20 {
            extra += 5
          } else if a == 0x22 || a == 0x2F || a == 0x5C {
            extra += 1
          }
          let b = text.unsafe_get(i + 1)
          if b < 0x20 {
            extra += 5
          } else if b == 0x22 || b == 0x2F || b == 0x5C {
            extra += 1
          }
          let c = text.unsafe_get(i + 2)
          if c < 0x20 {
            extra += 5
          } else if c == 0x22 || c == 0x2F || c == 0x5C {
            extra += 1
          }
          let d = text.unsafe_get(i + 3)
          if d < 0x20 {
            extra += 5
          } else if d == 0x22 || d == 0x2F || d == 0x5C {
            extra += 1
          }
          let e = text.unsafe_get(i + 4)
          if e < 0x20 {
            extra += 5
          } else if e == 0x22 || e == 0x2F || e == 0x5C {
            extra += 1
          }
          let f = text.unsafe_get(i + 5)
          if f < 0x20 {
            extra += 5
          } else if f == 0x22 || f == 0x2F || f == 0x5C {
            extra += 1
          }
          let g = text.unsafe_get(i + 6)
          if g < 0x20 {
            extra += 5
          } else if g == 0x22 || g == 0x2F || g == 0x5C {
            extra += 1
          }
          let h = text.unsafe_get(i + 7)
          if h < 0x20 {
            extra += 5
          } else if h == 0x22 || h == 0x2F || h == 0x5C {
            extra += 1
          }
          let j = text.unsafe_get(i + 8)
          if j < 0x20 {
            extra += 5
          } else if j == 0x22 || j == 0x2F || j == 0x5C {
            extra += 1
          }
          let k = text.unsafe_get(i + 9)
          if k < 0x20 {
            extra += 5
          } else if k == 0x22 || k == 0x2F || k == 0x5C {
            extra += 1
          }
          let l = text.unsafe_get(i + 10)
          if l < 0x20 {
            extra += 5
          } else if l == 0x22 || l == 0x2F || l == 0x5C {
            extra += 1
          }
          let m = text.unsafe_get(i + 11)
          if m < 0x20 {
            extra += 5
          } else if m == 0x22 || m == 0x2F || m == 0x5C {
            extra += 1
          }
          let n = text.unsafe_get(i + 12)
          if n < 0x20 {
            extra += 5
          } else if n == 0x22 || n == 0x2F || n == 0x5C {
            extra += 1
          }
          let o = text.unsafe_get(i + 13)
          if o < 0x20 {
            extra += 5
          } else if o == 0x22 || o == 0x2F || o == 0x5C {
            extra += 1
          }
          let p = text.unsafe_get(i + 14)
          if p < 0x20 {
            extra += 5
          } else if p == 0x22 || p == 0x2F || p == 0x5C {
            extra += 1
          }
          let q = text.unsafe_get(i + 15)
          if q < 0x20 {
            extra += 5
          } else if q == 0x22 || q == 0x2F || q == 0x5C {
            extra += 1
          }
          i += 16
        }
        while i < length {
          let unit = text.unsafe_get(i)
          if unit < 0x20 {
            extra += 5
          } else if unit == 0x22 || unit == 0x2F || unit == 0x5C {
            extra += 1
          }
          i += 1
        }
        if extra > reserve {
          fail(
            "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
          )
        }
        budget.units += length + 2 + extra
      }
      Number(number, repr~) => {
        if budget.nodes >= 1000000 {
          fail("limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes")
        }
        budget.nodes += 1
        if !number.is_finite() {
          fail(
            "invalid_value", 0, "non-finite numbers cannot be represented as JSON",
          )
        }
        match repr {
          Some(text) => {
            budget.add(text.length())
            validate_number_repr(number, text)
          }
          None => {
            if 32 > 16777216 - budget.units {
              fail(
                "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
              )
            }
            budget.units += 32
          }
        }
      }
      Array(_) | Object(_) =>
        measure_json_value(item, pretty, depth + 1, budget)
      _ => {
        if budget.nodes >= 1000000 {
          fail("limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes")
        }
        budget.nodes += 1
        if 5 > 16777216 - budget.units {
          fail(
            "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
          )
        }
        budget.units += 5
      }
    }
  } else {
    measure_json_value(item, pretty, depth + 1, budget)
  }
}

///|
fn measure_single_array_chain(
  item : Json,
  depth : Int32,
  budget : JsonBudget,
) -> Unit raise JmesPathError {
  let mut item = item
  let mut item_depth = depth
  while item_depth <= 256 {
    match item {
      Array(children) if children.length() == 1 => {
        if budget.nodes >= 1000000 {
          fail("limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes")
        }
        budget.nodes += 1
        if 2 > 16777216 - budget.units {
          fail(
            "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
          )
        }
        budget.units += 2
        if 1 > 16777216 - budget.units {
          fail(
            "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
          )
        }
        budget.units += 1
        item = children.unsafe_get(0)
        item_depth += 1
      }
      _ => break
    }
  }
  measure_json_compact(item, item_depth, budget)
}

///|
fn measure_json_compact(
  value : Json,
  depth : Int32,
  budget : JsonBudget,
) -> Unit raise JmesPathError {
  if depth > 256 {
    fail("limit_exceeded", 0, "JSON value exceeds depth 256")
  }
  if budget.nodes >= 1000000 {
    fail("limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes")
  }
  budget.nodes += 1
  match value {
    Array(items) => {
      if 2 > 16777216 - budget.units {
        fail(
          "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
        )
      }
      budget.units += 2
      let count = items.length()
      let mut index = if depth < 256 && count >= 8 {
        budget.scalar_prefix(items)
      } else {
        0
      }
      if depth < 256 && index < count && items.unsafe_get(index) is String(_) {
        while index < count {
          if 1 > 16777216 - budget.units {
            fail(
              "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
            )
          }
          budget.units += 1
          let item = items.unsafe_get(index)
          index += 1
          if item is String(text) {
            if budget.nodes >= 1000000 {
              fail(
                "limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes",
              )
            }
            budget.nodes += 1
            budget.string(text)
          } else {
            measure_json_compact(item, depth + 1, budget)
          }
        }
      } else if depth < 256 &&
        index < count &&
        items.unsafe_get(index) is Number(_, ..) {
        while index < count {
          if 1 > 16777216 - budget.units {
            fail(
              "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
            )
          }
          budget.units += 1
          let item = items.unsafe_get(index)
          index += 1
          match item {
            Number(number, repr~) => {
              if budget.nodes >= 1000000 {
                fail(
                  "limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes",
                )
              }
              budget.nodes += 1
              if !number.is_finite() {
                fail(
                  "invalid_value", 0, "non-finite numbers cannot be represented as JSON",
                )
              }
              match repr {
                Some(text) => {
                  budget.add(text.length())
                  validate_number_repr(number, text)
                }
                None => {
                  if 32 > 16777216 - budget.units {
                    fail(
                      "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
                    )
                  }
                  budget.units += 32
                }
              }
            }
            _ => measure_json_compact(item, depth + 1, budget)
          }
        }
      } else if count == 1 && depth < 256 && items.unsafe_get(0) is Array(_) {
        if 1 > 16777216 - budget.units {
          fail(
            "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
          )
        }
        budget.units += 1
        measure_single_array_chain(items.unsafe_get(0), depth + 1, budget)
      } else {
        let mut cursor = index
        while cursor < count {
          if 1 > 16777216 - budget.units {
            fail(
              "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
            )
          }
          budget.units += 1
          measure_json_compact(items.unsafe_get(cursor), depth + 1, budget)
          cursor += 1
        }
      }
    }
    Object(entries) => {
      if 2 > 16777216 - budget.units {
        fail(
          "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
        )
      }
      budget.units += 2
      let count = entries.length()
      if depth < 256 && count >= 1024 {
        entries.each((key, item) => {
          if item is (Null | True | False) {
            let key_length = key.length()
            let remaining = 16777216 - budget.units
            if key_length > remaining {
              fail("limit_exceeded", 0, "JSON string exceeds size budget")
            }
            if key_length + 2 > remaining {
              fail(
                "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
              )
            }
            if key_length + 5 > remaining {
              fail(
                "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
              )
            }
            let reserve = remaining - key_length - 5
            let mut extra = 0
            let mut key_index = 0
            while key_index + 8 <= key_length {
              let a = key.unsafe_get(key_index)
              if a == 0x22 || a == 0x2F || a == 0x5C {
                extra += 1
              } else if a < 0x20 {
                extra += 5
              }
              let b = key.unsafe_get(key_index + 1)
              if b == 0x22 || b == 0x2F || b == 0x5C {
                extra += 1
              } else if b < 0x20 {
                extra += 5
              }
              let c = key.unsafe_get(key_index + 2)
              if c == 0x22 || c == 0x2F || c == 0x5C {
                extra += 1
              } else if c < 0x20 {
                extra += 5
              }
              let d = key.unsafe_get(key_index + 3)
              if d == 0x22 || d == 0x2F || d == 0x5C {
                extra += 1
              } else if d < 0x20 {
                extra += 5
              }
              let e = key.unsafe_get(key_index + 4)
              if e == 0x22 || e == 0x2F || e == 0x5C {
                extra += 1
              } else if e < 0x20 {
                extra += 5
              }
              let f = key.unsafe_get(key_index + 5)
              if f == 0x22 || f == 0x2F || f == 0x5C {
                extra += 1
              } else if f < 0x20 {
                extra += 5
              }
              let g = key.unsafe_get(key_index + 6)
              if g == 0x22 || g == 0x2F || g == 0x5C {
                extra += 1
              } else if g < 0x20 {
                extra += 5
              }
              let h = key.unsafe_get(key_index + 7)
              if h == 0x22 || h == 0x2F || h == 0x5C {
                extra += 1
              } else if h < 0x20 {
                extra += 5
              }
              key_index += 8
            }
            while key_index < key_length {
              let unit = key.unsafe_get(key_index)
              if unit == 0x22 || unit == 0x2F || unit == 0x5C {
                extra += 1
              } else if unit < 0x20 {
                extra += 5
              }
              key_index += 1
            }
            let added = key_length + 5 + extra
            if extra > reserve {
              fail(
                "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
              )
            }
            budget.units += added
            if budget.nodes >= 1000000 {
              fail(
                "limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes",
              )
            }
            budget.nodes += 1
            if 5 > 16777216 - budget.units {
              fail(
                "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
              )
            }
            budget.units += 5
          } else if item is Number(number, repr~) {
            budget.key(key)
            if budget.nodes >= 1000000 {
              fail(
                "limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes",
              )
            }
            budget.nodes += 1
            if !number.is_finite() {
              fail(
                "invalid_value", 0, "non-finite numbers cannot be represented as JSON",
              )
            }
            match repr {
              Some(text) => {
                budget.add(text.length())
                validate_number_repr(number, text)
              }
              None => {
                if 32 > 16777216 - budget.units {
                  fail(
                    "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
                  )
                }
                budget.units += 32
              }
            }
          } else {
            measure_json_entry(key, item, false, depth, budget)
          }
        })
      } else {
        entries.each((key, item) => {
          measure_json_entry(key, item, false, depth, budget)
        })
      }
    }
    String(text) => budget.string(text)
    Number(number, repr~) => {
      if !number.is_finite() {
        fail(
          "invalid_value", 0, "non-finite numbers cannot be represented as JSON",
        )
      }
      match repr {
        Some(text) => {
          budget.add(text.length())
          validate_number_repr(number, text)
        }
        None => {
          if 32 > 16777216 - budget.units {
            fail(
              "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
            )
          }
          budget.units += 32
        }
      }
    }
    _ => {
      if 5 > 16777216 - budget.units {
        fail(
          "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
        )
      }
      budget.units += 5
    }
  }
}

///|
fn measure_json_value(
  value : Json,
  pretty : Bool,
  depth : Int32,
  budget : JsonBudget,
) -> Unit raise JmesPathError {
  if !pretty {
    measure_json_compact(value, depth, budget)
    return
  }
  if depth > 256 {
    fail("limit_exceeded", 0, "JSON value exceeds depth 256")
  }
  if budget.nodes >= 1000000 {
    fail("limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes")
  }
  budget.nodes += 1
  if pretty {
    budget.add(2 * depth + 2)
  }
  match value {
    Array(items) => {
      if 2 > 16777216 - budget.units {
        fail(
          "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
        )
      }
      budget.units += 2
      if pretty {
        let width = 2 * depth + 2
        if width > 16777216 - budget.units {
          fail(
            "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
          )
        }
        budget.units += width
      }
      let count = items.length()
      let mut index = if !pretty && depth < 256 && count >= 8 {
        budget.scalar_prefix(items)
      } else {
        0
      }
      if !pretty &&
        depth < 256 &&
        index < count &&
        items.unsafe_get(index) is String(_) {
        while index < count {
          if 1 > 16777216 - budget.units {
            fail(
              "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
            )
          }
          budget.units += 1
          let item = items.unsafe_get(index)
          index += 1
          if item is String(text) {
            if budget.nodes >= 1000000 {
              fail(
                "limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes",
              )
            }
            budget.nodes += 1
            budget.string(text)
          } else {
            measure_json_value(item, pretty, depth + 1, budget)
          }
        }
      } else if !pretty &&
        depth < 256 &&
        index < count &&
        items.unsafe_get(index) is Number(_, ..) {
        while index < count {
          if 1 > 16777216 - budget.units {
            fail(
              "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
            )
          }
          budget.units += 1
          let item = items.unsafe_get(index)
          index += 1
          match item {
            Number(number, repr~) => {
              if budget.nodes >= 1000000 {
                fail(
                  "limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes",
                )
              }
              budget.nodes += 1
              if !number.is_finite() {
                fail(
                  "invalid_value", 0, "non-finite numbers cannot be represented as JSON",
                )
              }
              match repr {
                Some(text) => {
                  budget.add(text.length())
                  validate_number_repr(number, text)
                }
                None => {
                  if 32 > 16777216 - budget.units {
                    fail(
                      "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
                    )
                  }
                  budget.units += 32
                }
              }
            }
            _ => measure_json_value(item, pretty, depth + 1, budget)
          }
        }
      } else {
        for i in index..<count {
          if 1 > 16777216 - budget.units {
            fail(
              "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
            )
          }
          budget.units += 1
          measure_json_value(items.unsafe_get(i), pretty, depth + 1, budget)
        }
      }
    }
    Object(entries) => {
      if 2 > 16777216 - budget.units {
        fail(
          "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
        )
      }
      budget.units += 2
      if pretty {
        let width = 2 * depth + 2
        if width > 16777216 - budget.units {
          fail(
            "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
          )
        }
        budget.units += width
      }
      let count = entries.length()
      if count >= 1024 && !pretty && depth < 256 {
        entries.each((key, item) => {
          if item is (Null | True | False) {
            budget.key(key)
            if budget.nodes >= 1000000 {
              fail(
                "limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes",
              )
            }
            budget.nodes += 1
            if 5 > 16777216 - budget.units {
              fail(
                "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
              )
            }
            budget.units += 5
          } else {
            measure_json_entry(key, item, pretty, depth, budget)
          }
        })
      } else {
        entries.each((key, item) => {
          measure_json_entry(key, item, pretty, depth, budget)
        })
      }
    }
    String(text) => budget.string(text)
    Number(number, repr~) => {
      if !number.is_finite() {
        fail(
          "invalid_value", 0, "non-finite numbers cannot be represented as JSON",
        )
      }
      match repr {
        Some(text) => {
          budget.add(text.length())
          validate_number_repr(number, text)
        }
        None => {
          if 32 > 16777216 - budget.units {
            fail(
              "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
            )
          }
          budget.units += 32
        }
      }
    }
    _ => {
      if 5 > 16777216 - budget.units {
        fail(
          "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
        )
      }
      budget.units += 5
    }
  }
}

///|
fn measure_json_iterative(
  value : Json,
  pretty : Bool,
  initial_depth : Int32,
  budget : JsonBudget,
) -> Unit raise JmesPathError {
  let stack : Array[JsonFrame] = []
  walk~: for current = value {
    let depth = initial_depth + stack.length()
    if depth > 256 {
      fail("limit_exceeded", 0, "JSON value exceeds depth 256")
    }
    if budget.nodes >= 1000000 {
      fail("limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes")
    }
    budget.nodes += 1
    if pretty {
      budget.add(2 * depth + 2)
    }
    match current {
      Array(items) => {
        budget.add(2)
        if pretty {
          budget.add(2 * depth + 2)
        }
        let count = items.length()
        let index = if !pretty && depth < 256 && count >= 8 {
          budget.scalar_prefix(items)
        } else {
          0
        }
        if index < count {
          stack.push(Items({ items, size: count, index, }))
        }
      }
      Object(entries) => {
        budget.add(2)
        if pretty {
          budget.add(2 * depth + 2)
        }
        let size = entries.length()
        if size == 1 {
          let mut child = Json::null()
          entries.each((key, item) => {
            budget.key(key)
            child = item
          })
          stack.push(EndObject)
          continue walk~ child
        } else if size > 0 {
          stack.push(Members(entries.iter()))
        }
      }
      String(text) => budget.string(text)
      Number(number, repr~) => {
        if !number.is_finite() {
          fail(
            "invalid_value", 0, "non-finite numbers cannot be represented as JSON",
          )
        }
        match repr {
          Some(text) => {
            budget.add(text.length())
            validate_number_repr(number, text)
          }
          None => {
            if 32 > 16777216 - budget.units {
              fail(
                "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
              )
            }
            budget.units += 32
          }
        }
      }
      _ => {
        if 5 > 16777216 - budget.units {
          fail(
            "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
          )
        }
        budget.units += 5
      }
    }
    while stack.length() > 0 {
      let top = stack.length() - 1
      match stack.unsafe_get(top) {
        Items(cursor) =>
          if cursor.index < cursor.size {
            if 1 > 16777216 - budget.units {
              fail(
                "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
              )
            }
            budget.units += 1
            let item = cursor.items.unsafe_get(cursor.index)
            cursor.index += 1
            continue walk~ item
          }
        EndObject => ()
        Members(members) => {
          let member_depth = initial_depth + stack.length()
          while members.next() is Some((key, item)) {
            budget.key(key)
            if !pretty && item is (Null | True | False) {
              if member_depth > 256 {
                fail("limit_exceeded", 0, "JSON value exceeds depth 256")
              }
              if budget.nodes >= 1000000 {
                fail(
                  "limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes",
                )
              }
              budget.nodes += 1
              if 5 > 16777216 - budget.units {
                fail(
                  "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
                )
              }
              budget.units += 5
              continue
            }
            if !pretty && item is Number(number, repr~) {
              if member_depth > 256 {
                fail("limit_exceeded", 0, "JSON value exceeds depth 256")
              }
              if budget.nodes >= 1000000 {
                fail(
                  "limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes",
                )
              }
              budget.nodes += 1
              if !number.is_finite() {
                fail(
                  "invalid_value", 0, "non-finite numbers cannot be represented as JSON",
                )
              }
              match repr {
                Some(text) => {
                  budget.add(text.length())
                  validate_number_repr(number, text)
                }
                None => {
                  if 32 > 16777216 - budget.units {
                    fail(
                      "limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units",
                    )
                  }
                  budget.units += 32
                }
              }
              continue
            }
            continue walk~ item
          }
        }
      }
      stack.pop() |> ignore
    }
    break walk~
  }
}

///|
fn measure_json(
  value : Json,
  pretty : Bool,
  initial_depth~ : Int32 = 0,
) -> JsonBudget raise JmesPathError {
  let budget = { nodes: 0, units: 0, }
  match value {
    Array(items) if items.length() >= 8 =>
      if pretty {
        measure_json_value(value, true, initial_depth, budget)
      } else {
        measure_json_compact(value, initial_depth, budget)
      }
    Object(entries) if entries.length() >= 8 =>
      if pretty {
        measure_json_value(value, true, initial_depth, budget)
      } else {
        measure_json_compact(value, initial_depth, budget)
      }
    Array(_) | Object(_) =>
      if pretty {
        measure_json_iterative(value, pretty, initial_depth, budget)
      } else {
        measure_json_compact(value, initial_depth, budget)
      }
    _ => measure_json_iterative(value, pretty, initial_depth, budget)
  }
  budget
}

///|
fn check_json_size(value : Json, pretty : Bool) -> Unit raise JmesPathError {
  measure_json(value, pretty) |> ignore
}

///|
/// Serialize after checking nesting, expanded node count, and a conservative
/// output-size estimate. Pretty output uses two spaces and is also bounded.
pub fn stringify_bounded(
  value : Json,
  pretty~ : Bool = false,
) -> String raise JmesPathError {
  check_json_size(value, pretty)
  value.stringify(indent=if pretty { 2 } else { 0 })
}
