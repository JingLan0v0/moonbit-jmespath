///|
priv struct JsonArrayCursor {
  items : Array[Json]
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
  let added = length + 5 + extra
  if added > remaining {
    fail("limit_exceeded", 0, "JSON output estimate exceeds 16 Mi UTF-16 units")
  }
  self.units += added
}

///|
fn validate_number_repr(
  number : Double,
  text : String,
) -> Unit raise JmesPathError {
  if text.length() <= 24 && number.to_string() == text {
    return
  }
  for i in 0..<text.length() {
    let unit = text.unsafe_get(i)
    if !(ascii_digit(unit) ||
      unit == 45 ||
      unit == 43 ||
      unit == 46 ||
      unit == 101 ||
      unit == 69) {
      fail("invalid_value", 0, "invalid numeric representation")
    }
  }
  guard parse_number_text(text) is Some(Number(value, ..)) && value == number else {
    fail("invalid_value", 0, "numeric representation disagrees with value")
  }
}

///|
fn JsonBudget::numeric_prefix(self : JsonBudget, items : Array[Json]) -> Int32 {
  let mut index = 0
  let limit = items
    .length()
    .min(1000000 - self.nodes)
    .min((16777216 - self.units) / 33)
  while index < limit {
    guard items[index] is Number(number, repr=None) && number.is_finite() else {
      break
    }
    index += 1
  }
  self.nodes += index
  self.units += index * 33
  index
}

///|
fn measure_json_value(
  value : Json,
  pretty : Bool,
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
  if pretty {
    budget.add(2 * depth + 2)
  }
  match value {
    Array(items) => {
      budget.add(2)
      if pretty {
        budget.add(2 * depth + 2)
      }
      let index = if !pretty && depth < 256 && items.length() >= 8 {
        budget.numeric_prefix(items)
      } else {
        0
      }
      for i in index..<items.length() {
        budget.add(1)
        measure_json_value(items.unsafe_get(i), pretty, depth + 1, budget)
      }
    }
    Object(entries) => {
      budget.add(2)
      if pretty {
        budget.add(2 * depth + 2)
      }
      entries.each((key, item) => {
        budget.key(key)
        measure_json_value(item, pretty, depth + 1, budget)
      })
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
        let index = if !pretty && depth < 256 && items.length() >= 8 {
          budget.numeric_prefix(items)
        } else {
          0
        }
        if index < items.length() {
          stack.push(Items({ items, index, }))
        }
      }
      Object(entries) => {
        budget.add(2)
        if pretty {
          budget.add(2 * depth + 2)
        }
        if entries.length() == 1 {
          let mut child = Json::null()
          entries.each((key, item) => {
            budget.key(key)
            child = item
          })
          stack.push(EndObject)
          continue walk~ child
        } else if !entries.is_empty() {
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
    while !stack.is_empty() {
      match stack.unsafe_get(stack.length() - 1) {
        Items(cursor) =>
          if cursor.index < cursor.items.length() {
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
        Members(members) =>
          if members.next() is Some((key, item)) {
            budget.key(key)
            continue walk~ item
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
      measure_json_value(value, pretty, initial_depth, budget)
    Object(entries) if entries.length() >= 8 =>
      measure_json_value(value, pretty, initial_depth, budget)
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
