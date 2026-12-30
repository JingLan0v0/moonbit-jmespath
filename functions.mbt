///|
fn require_arity(
  name : String,
  actual : Int32,
  expected : Int32,
) -> Unit raise JmesPathError {
  if actual != expected {
    fail(
      "invalid_arity",
      0,
      "\{name} expects \{expected} argument(s), got \{actual}",
    )
  }
}

///|
fn require_min_arity(
  name : String,
  actual : Int32,
  minimum : Int32,
) -> Unit raise JmesPathError {
  if actual < minimum {
    fail(
      "invalid_arity",
      0,
      "\{name} expects at least \{minimum} argument(s), got \{actual}",
    )
  }
}

///|
fn[T] invalid_type(name : String) -> T raise JmesPathError {
  fail("invalid_type", 0, "invalid argument type for " + name)
}

///|
fn evaluate_args(
  args : Array[Expr],
  data : Json,
  state : EvalState,
) -> Array[Json] raise JmesPathError {
  if args.length() == 1 {
    return [evaluate(args[0], data, state)]
  }
  if args.length() == 2 {
    let first = evaluate(args[0], data, state)
    let second = evaluate(args[1], data, state)
    return [first, second]
  }
  let values : Array[Json] = Array(capacity=args.length())
  for arg in args {
    values.push(evaluate(arg, data, state))
  }
  values
}

///|
fn homogeneous_order(
  values : Array[Json],
  name : String,
  state : EvalState,
) -> Int32 raise JmesPathError {
  if values.is_empty() {
    return 0
  }
  match values.unsafe_get(0) {
    Number(_, ..) => {
      let count = values.length()
      let available = state.limits.max_steps - state.steps
      let limit = if count < available { count } else { available }
      let mut i = 0
      while i + 1 < limit {
        if !(values.unsafe_get(i) is Number(_, ..)) {
          state.steps += i + 1
          return invalid_type(name)
        }
        if !(values.unsafe_get(i + 1) is Number(_, ..)) {
          state.steps += i + 2
          return invalid_type(name)
        }
        i += 2
      }
      if i < limit {
        if !(values.unsafe_get(i) is Number(_, ..)) {
          state.steps += i + 1
          return invalid_type(name)
        }
        i += 1
      }
      state.steps += limit
      if limit < count {
        fail("limit_exceeded", 0, "evaluation exceeds max_steps")
      }
      1
    }
    String(_) => {
      let count = values.length()
      let available = state.limits.max_steps - state.steps
      let limit = if count < available { count } else { available }
      let mut i = 0
      while i + 1 < limit {
        if !(values.unsafe_get(i) is String(_)) {
          state.steps += i + 1
          return invalid_type(name)
        }
        if !(values.unsafe_get(i + 1) is String(_)) {
          state.steps += i + 2
          return invalid_type(name)
        }
        i += 2
      }
      if i < limit {
        if !(values.unsafe_get(i) is String(_)) {
          state.steps += i + 1
          return invalid_type(name)
        }
        i += 1
      }
      state.steps += limit
      if limit < count {
        fail("limit_exceeded", 0, "evaluation exceeds max_steps")
      }
      2
    }
    _ => invalid_type(name)
  }
}

///|
fn compare_string_keys(
  left : Json,
  right : Json,
  state : EvalState,
) -> Int32 raise JmesPathError {
  guard left is String(a) && right is String(b) else {
    state.tick()
    return 0
  }
  compare_string_values(a, b, state)
}

///|
fn function_length(value : Json, state : EvalState) -> Json raise JmesPathError {
  match value {
    String(text) => {
      let length = text.length()
      let available = state.limits.max_steps - state.steps
      if length - length / 2 > available {
        fail("limit_exceeded", 0, "evaluation exceeds max_steps")
      }
      let mut index = 0
      while index + 8 <= length &&
            text.unsafe_get(index) < 0xd800 &&
            text.unsafe_get(index + 1) < 0xd800 &&
            text.unsafe_get(index + 2) < 0xd800 &&
            text.unsafe_get(index + 3) < 0xd800 &&
            text.unsafe_get(index + 4) < 0xd800 &&
            text.unsafe_get(index + 5) < 0xd800 &&
            text.unsafe_get(index + 6) < 0xd800 &&
            text.unsafe_get(index + 7) < 0xd800 {
        index += 8
      }
      while index < length && text.unsafe_get(index) < 0xd800 {
        index += 1
      }
      if index == length {
        state.charge(length)
        return Json::number(length.to_double())
      }
      let mut count = length
      while index < length {
        let unit = text.unsafe_get(index)
        index += 1
        if unit.is_leading_surrogate() &&
          index < length &&
          text.unsafe_get(index).is_trailing_surrogate() {
          index += 1
          count -= 1
        }
      }
      state.charge(count)
      Json::number(count.to_double())
    }
    Array(items) => Json::number(items.length().to_double())
    Object(entries) => Json::number(entries.length().to_double())
    _ => invalid_type("length")
  }
}

///|
fn function_contains(
  subject : Json,
  search : Json,
  state : EvalState,
) -> Json raise JmesPathError {
  match subject {
    String(text) =>
      match search {
        String(needle) => Json::boolean(text.contains(needle))
        _ => invalid_type("contains")
      }
    Array(items) => {
      if items.is_empty() {
        return Json::boolean(false)
      }
      if search is Number(needle, ..) {
        let count = items.length()
        let allowed = (state.limits.max_steps - state.steps) / 2
        let limit = if count < allowed { count } else { allowed }
        let mut i = 0
        while i + 3 < limit {
          if items.unsafe_get(i) is Number(value, ..) && value == needle {
            state.steps += (i + 1) * 2
            return Json::boolean(true)
          }
          if items.unsafe_get(i + 1) is Number(value, ..) && value == needle {
            state.steps += (i + 2) * 2
            return Json::boolean(true)
          }
          if items.unsafe_get(i + 2) is Number(value, ..) && value == needle {
            state.steps += (i + 3) * 2
            return Json::boolean(true)
          }
          if items.unsafe_get(i + 3) is Number(value, ..) && value == needle {
            state.steps += (i + 4) * 2
            return Json::boolean(true)
          }
          i += 4
        }
        while i < limit {
          if items.unsafe_get(i) is Number(value, ..) && value == needle {
            state.steps += (i + 1) * 2
            return Json::boolean(true)
          }
          i += 1
        }
        state.steps += limit * 2
        if limit < count {
          fail("limit_exceeded", 0, "evaluation exceeds max_steps")
        }
        return Json::boolean(false)
      }
      if search is String(needle) {
        let width = needle.length()
        for item in items {
          if 2 > state.limits.max_steps - state.steps {
            fail("limit_exceeded", 0, "evaluation exceeds max_steps")
          }
          state.steps += 2
          if item is String(text) {
            let cost = text.length().max(width)
            if cost > state.limits.max_steps - state.steps {
              fail("limit_exceeded", 0, "evaluation exceeds max_steps")
            }
            state.steps += cost
            if text == needle {
              return Json::boolean(true)
            }
          }
        }
        return Json::boolean(false)
      }
      if search is (Null | True | False) {
        let count = items.length()
        let allowed = (state.limits.max_steps - state.steps) / 2
        let limit = if count < allowed { count } else { allowed }
        let mut i = 0
        while i < limit {
          let hit = match (items.unsafe_get(i), search) {
            (Null, Null) | (True, True) | (False, False) => true
            _ => false
          }
          if hit {
            state.steps += (i + 1) * 2
            return Json::boolean(true)
          }
          i += 1
        }
        state.steps += limit * 2
        if limit < count {
          fail("limit_exceeded", 0, "evaluation exceeds max_steps")
        }
        return Json::boolean(false)
      }
      let empty_array = search is Array(xs) && xs.is_empty()
      if empty_array || (search is Object(fields) && fields.is_empty()) {
        let count = items.length()
        let limit = count.min((state.limits.max_steps - state.steps) / 2)
        let mut i = 0
        while i < limit {
          let hit = match items.unsafe_get(i) {
            Array(values) => empty_array && values.is_empty()
            Object(entries) => !empty_array && entries.is_empty()
            _ => false
          }
          if hit {
            state.steps += (i + 1) * 2
            return Json::boolean(true)
          }
          i += 1
        }
        state.steps += limit * 2
        if limit < count {
          fail("limit_exceeded", 0, "evaluation exceeds max_steps")
        }
        return Json::boolean(false)
      }
      if search is Array(keys) && keys.length() == 1 {
        let key = keys.unsafe_get(0)
        if key is Number(expected, ..) {
          for item in items {
            state.charge(2)
            if item is Array(values) && values.length() == 1 {
              state.tick()
              if values.unsafe_get(0) is Number(value, ..) && value == expected {
                return Json::boolean(true)
              }
            }
          }
          return Json::boolean(false)
        }
        if key is String(expected) {
          let width = expected.length()
          for item in items {
            state.charge(2)
            if item is Array(values) && values.length() == 1 {
              state.tick()
              if values.unsafe_get(0) is String(value) {
                state.charge(width.max(value.length()))
                if value == expected {
                  return Json::boolean(true)
                }
              }
            }
          }
          return Json::boolean(false)
        }
      }
      let needle_object : (String, Json)? = match search {
        Object(entries) =>
          if entries.length() == 1 {
            entries.iter().next()
          } else {
            None
          }
        _ => None
      }
      let stack : Array[EqualityFrame] = []
      match needle_object {
        Some((needle_key, needle_value)) => {
          let key_length = needle_key.length()
          for item in items {
            if item is Object(candidate) &&
              candidate.length() == 1 &&
              candidate.get(needle_key) is Some(value) {
              state.tick()
              if 1 > state.limits.max_steps - state.steps {
                fail("limit_exceeded", 0, "evaluation exceeds max_steps")
              }
              state.steps += 1
              state.charge(key_length)
              let mut equal = false
              match needle_value {
                Number(expected, ..) => {
                  state.tick()
                  equal = value is Number(actual, ..) && actual == expected
                }
                String(expected) => {
                  state.tick()
                  if value is String(actual) {
                    state.charge(Int32::max(actual.length(), expected.length()))
                    equal = actual == expected
                  }
                }
                Null => {
                  state.tick()
                  equal = value is Null
                }
                True => {
                  state.tick()
                  equal = value is True
                }
                False => {
                  state.tick()
                  equal = value is False
                }
                Array(_) | Object(_) =>
                  equal = json_equal(value, needle_value, state, stack~)
              }
              if equal {
                return Json::boolean(true)
              }
              continue
            }
            if 1 > state.limits.max_steps - state.steps {
              fail("limit_exceeded", 0, "evaluation exceeds max_steps")
            }
            state.steps += 1
            if json_equal(item, search, state, stack~) {
              return Json::boolean(true)
            }
          }
        }
        None =>
          for item in items {
            if 1 > state.limits.max_steps - state.steps {
              fail("limit_exceeded", 0, "evaluation exceeds max_steps")
            }
            state.steps += 1
            if json_equal(item, search, state, stack~) {
              return Json::boolean(true)
            }
          }
      }
      Json::boolean(false)
    }
    _ => invalid_type("contains")
  }
}

///|
fn function_numeric_array(
  name : String,
  value : Json,
  average : Bool,
  state : EvalState,
) -> Json raise JmesPathError {
  guard value is Array(items) else { return invalid_type(name) }
  let mut total = 0.0
  if items.length() <= state.limits.max_steps - state.steps {
    state.steps += items.length()
    for item in items {
      guard item is Number(number, ..) else { return invalid_type(name) }
      total += number
    }
  } else {
    for item in items {
      state.tick()
      guard item is Number(number, ..) else { return invalid_type(name) }
      total += number
    }
  }
  if average {
    if items.is_empty() {
      Json::null()
    } else if total.is_inf() {
      Json::number(average_after_overflow(items, state))
    } else {
      Json::number(total / items.length().to_double())
    }
  } else {
    Json::number(total)
  }
}

///|
fn add_expansion(
  partials : Array[Double],
  term : Double,
  state : EvalState,
) -> Unit raise JmesPathError {
  let mut term = term
  let mut keep = 0
  for partial in partials {
    state.tick()
    let (large, small) = if term.abs() < partial.abs() {
      (partial, term)
    } else {
      (term, partial)
    }
    let rounded = large + small
    let residual = small - (rounded - large)
    if residual != 0.0 {
      partials[keep] = residual
      keep += 1
    }
    term = rounded
  }
  partials.truncate(keep)
  if term != 0.0 {
    partials.push(term)
  }
}

///|
fn split_product(value : Double) -> (Double, Double) {
  let splitter = 134217729.0
  let scaled = splitter * value
  (scaled - (scaled - value), value - (scaled - (scaled - value)))
}

///|
fn two_product(left : Double, right : Double) -> (Double, Double) {
  let product = left * right
  let (left_high, left_low) = split_product(left)
  let (right_high, right_low) = split_product(right)
  let error = left_high * right_high -
    product +
    left_high * right_low +
    left_low * right_high +
    left_low * right_low
  (product, error)
}

///|
fn average_after_overflow(
  items : Array[Json],
  state : EvalState,
) -> Double raise JmesPathError {
  guard items[0] is Number(first, ..) else { return invalid_type("avg") }
  let count = items.length().to_double()
  let mut scale = 2.0
  while scale < 2.0 * count {
    scale *= 2.0
  }
  let partials : Array[Double] = []
  let tiny : Array[Double] = []
  let mut minimum = first
  let mut maximum = first
  for item in items {
    state.tick()
    guard item is Number(number, ..) else { return invalid_type("avg") }
    let mut term = number / scale
    if number != 0.0 && term.abs() < 2.2250738585072014e-308 {
      add_expansion(tiny, number, state)
    } else {
      let mut keep = 0
      for partial in partials {
        state.tick()
        let (large, small) = if term.abs() < partial.abs() {
          (partial, term)
        } else {
          (term, partial)
        }
        let rounded = large + small
        let residual = small - (rounded - large)
        if residual != 0.0 {
          partials[keep] = residual
          keep += 1
        }
        term = rounded
      }
      partials.truncate(keep)
      if term != 0.0 {
        partials.push(term)
      }
    }
    minimum = minimum.min(number)
    maximum = maximum.max(number)
  }
  if tiny.is_empty() {
    let mut total = 0.0
    for partial in partials {
      state.tick()
      total += partial
    }
    return (total * (scale / count)).max(minimum).min(maximum)
  }
  let mut total = 0.0
  let mut absolute = 0.0
  for partial in partials {
    state.tick()
    total += partial
    absolute += partial.abs()
  }
  let mut tiny_total = 0.0
  for partial in tiny {
    state.tick()
    tiny_total += partial
  }
  let maximum_finite = 1.7976931348623157e308
  if absolute <= maximum_finite / scale {
    let merged : Array[Double] = []
    for partial in partials {
      add_expansion(merged, partial * scale, state)
    }
    for partial in tiny {
      add_expansion(merged, partial, state)
    }
    let mut sum = 0.0
    for partial in merged {
      state.tick()
      sum += partial
    }
    let mut quotient = sum / count
    if quotient.abs() < 1.7976931348623157e308 / 134217729.0 {
      let (product, product_error) = two_product(quotient, count)
      let remainder = merged.copy()
      add_expansion(remainder, -product, state)
      add_expansion(remainder, -product_error, state)
      let mut rest = 0.0
      for partial in remainder {
        state.tick()
        rest += partial
      }
      quotient += rest / count
    }
    quotient.max(minimum).min(maximum)
  } else {
    (total * (scale / count) + tiny_total / count).max(minimum).min(maximum)
  }
}

///|
fn function_extreme(
  name : String,
  value : Json,
  maximum : Bool,
  state : EvalState,
) -> Json raise JmesPathError {
  guard value is Array(items) else { return invalid_type(name) }
  if items.is_empty() {
    return Json::null()
  }
  let mut best = items[0]
  if best is Number(first, ..) {
    let mut best_number = first
    let count = items.length()
    let available = state.limits.max_steps - state.steps
    let limit = count.min(available)
    if maximum {
      for i in 1..<limit {
        guard items.unsafe_get(i) is Number(number, ..) else {
          state.steps += i + 1
          return invalid_type(name)
        }
        if number > best_number {
          best = items.unsafe_get(i)
          best_number = number
        }
      }
    } else {
      for i in 1..<limit {
        guard items.unsafe_get(i) is Number(number, ..) else {
          state.steps += i + 1
          return invalid_type(name)
        }
        if number < best_number {
          best = items.unsafe_get(i)
          best_number = number
        }
      }
    }
    state.steps += limit
    if limit < count {
      fail("limit_exceeded", 0, "evaluation exceeds max_steps")
    }
    state.charge(count - 1)
    return best
  }
  ignore(homogeneous_order(items, name, state))
  for i = 1; i < items.length(); i = i + 1 {
    let order = compare_string_keys(items[i], best, state)
    if (maximum && order > 0) || (!maximum && order < 0) {
      best = items[i]
    }
  }
  best
}

///|
fn function_sort(value : Json, state : EvalState) -> Json raise JmesPathError {
  guard value is Array(items) else { return invalid_type("sort") }
  let count = items.length()
  state.add_results(count)
  let kind = homogeneous_order(items, "sort", state)
  if count <= 1 {
    state.charge(count * 2)
    return Json::array(items.copy())
  }
  let ordered = if kind == 1 {
    bounded_sort_numeric(items, items, state)
  } else {
    bounded_sort_strings(items, items, state)
  }
  Json::array(ordered)
}

///|
fn json_type(value : Json) -> String {
  match value {
    Null => "null"
    True | False => "boolean"
    Number(_, ..) => "number"
    String(_) => "string"
    Array(_) => "array"
    Object(_) => "object"
  }
}

///|
fn field_values(items : Array[Json], key : String) -> Array[Json] {
  let count = items.length()
  let values = Array::make(count, Json::null())
  let mut i = 0
  while i < count {
    if items.unsafe_get(i) is Object(fields) && !fields.is_empty() {
      if fields.get(key) is Some(value) {
        values.unsafe_set(i, value)
      }
    }
    i += 1
  }
  values
}

///|
fn evaluate_expref_function(
  name : String,
  args : Array[Expr],
  data : Json,
  state : EvalState,
) -> Json raise JmesPathError {
  require_arity(name, args.length(), 2)
  let (array_expr, reference) = if name == "map" {
    guard args[0] is ExpressionRef(reference) else { return invalid_type(name) }
    (args[1], reference)
  } else {
    guard args[1] is ExpressionRef(reference) else { return invalid_type(name) }
    (args[0], reference)
  }
  guard evaluate(array_expr, data, state) is Array(items) else {
    return invalid_type(name)
  }
  if name == "map" {
    let remaining = state.limits.max_results - state.results
    let count = items.length()
    if state.depth < 128 &&
      count <= remaining &&
      count <= state.limits.max_steps - state.steps {
      match reference {
        Current => {
          state.steps += count
          state.results += count
          return Json::array(items.copy())
        }
        Field(key) => {
          state.steps += count
          state.results += count
          return Json::array(field_values(items, key))
        }
        _ => ()
      }
    }
    let capacity = if items.length() < remaining {
      items.length()
    } else {
      remaining
    }
    let mapped : Array[Json] = Array(capacity~)
    for item in items {
      let value = evaluate(reference, item, state)
      if 1 > state.limits.max_results - state.results {
        fail("limit_exceeded", 0, "evaluation exceeds max_results")
      }
      state.results += 1
      mapped.push(value)
    }
    return Json::array(mapped)
  }
  if items.is_empty() {
    return if name == "sort_by" { Json::array([]) } else { Json::null() }
  }
  if name == "sort_by" {
    state.add_results(items.length())
  }
  let keys = if state.depth < 128 &&
    items.length() <= state.limits.max_steps - state.steps &&
    reference is (Current | Field(_)) {
    state.charge(items.length())
    match reference {
      Field(key) => field_values(items, key)
      _ => items
    }
  } else {
    items.map(item => evaluate(reference, item, state))
  }
  let kind = homogeneous_order(keys, name, state)
  if name == "sort_by" {
    let sorted = if kind == 1 {
      bounded_sort_numeric(items, keys, state)
    } else {
      bounded_sort_strings(items, keys, state)
    }
    return Json::array(sorted)
  }
  let maximum = name == "max_by"
  let mut best = 0
  if kind == 1 {
    guard keys.unsafe_get(0) is Number(first, ..) else {
      return invalid_type(name)
    }
    let mut best_number = first
    for i = 1; i < keys.length(); i = i + 1 {
      state.tick()
      guard keys.unsafe_get(i) is Number(number, ..) else {
        return invalid_type(name)
      }
      if (maximum && number > best_number) || (!maximum && number < best_number) {
        best = i
        best_number = number
      }
    }
    return items.unsafe_get(best)
  }
  for i = 1; i < keys.length(); i = i + 1 {
    let order = compare_string_keys(
      keys.unsafe_get(i),
      keys.unsafe_get(best),
      state,
    )
    if (maximum && order > 0) || (!maximum && order < 0) {
      best = i
    }
  }
  items.unsafe_get(best)
}

///|
fn evaluate_function(
  name : String,
  args : Array[Expr],
  data : Json,
  state : EvalState,
) -> Json raise JmesPathError {
  if name == "map" || name == "sort_by" || name == "max_by" || name == "min_by" {
    return evaluate_expref_function(name, args, data, state)
  }
  let values = evaluate_args(args, data, state)
  match name {
    "abs" => {
      require_arity(name, values.length(), 1)
      guard values[0] is Number(value, ..) else { return invalid_type(name) }
      Json::number(value.abs())
    }
    "avg" => {
      require_arity(name, values.length(), 1)
      function_numeric_array(name, values[0], true, state)
    }
    "ceil" => {
      require_arity(name, values.length(), 1)
      guard values[0] is Number(value, ..) else { return invalid_type(name) }
      Json::number(value.ceil())
    }
    "contains" => {
      require_arity(name, values.length(), 2)
      function_contains(values[0], values[1], state)
    }
    "ends_with" => {
      require_arity(name, values.length(), 2)
      guard values[0] is String(subject) && values[1] is String(suffix) else {
        return invalid_type(name)
      }
      Json::boolean(subject.has_suffix(suffix))
    }
    "floor" => {
      require_arity(name, values.length(), 1)
      guard values[0] is Number(value, ..) else { return invalid_type(name) }
      Json::number(value.floor())
    }
    "join" => {
      require_arity(name, values.length(), 2)
      guard values[0] is String(separator) && values[1] is Array(items) else {
        return invalid_type(name)
      }
      let mut units = 0
      let output = StringBuilder()
      if items.is_empty() {
        return Json::string("")
      }
      let batch_ticks = items.length() <= state.limits.max_steps - state.steps
      if batch_ticks {
        state.charge(items.length())
        let separator_size = separator.length()
        guard items[0] is String(first) else { return invalid_type(name) }
        if first.length() > 16777216 - units {
          fail("limit_exceeded", 0, "join exceeds string size budget")
        }
        units += first.length()
        output.write_string(first)
        for i in 1..<items.length() {
          guard items.unsafe_get(i) is String(text) else {
            return invalid_type(name)
          }
          if separator_size > 16777216 - units {
            fail("limit_exceeded", 0, "join exceeds string size budget")
          }
          units += separator_size
          if text.length() > 16777216 - units {
            fail("limit_exceeded", 0, "join exceeds string size budget")
          }
          units += text.length()
          output.write_string(separator)
          output.write_string(text)
        }
      } else {
        state.tick()
        guard items[0] is String(first) else { return invalid_type(name) }
        if first.length() > 16777216 - units {
          fail("limit_exceeded", 0, "join exceeds string size budget")
        }
        units += first.length()
        output.write_string(first)
        let separator_size = separator.length()
        for i in 1..<items.length() {
          state.tick()
          guard items.unsafe_get(i) is String(text) else {
            return invalid_type(name)
          }
          if separator_size > 16777216 - units {
            fail("limit_exceeded", 0, "join exceeds string size budget")
          }
          units += separator_size
          if text.length() > 16777216 - units {
            fail("limit_exceeded", 0, "join exceeds string size budget")
          }
          units += text.length()
          output.write_string(separator)
          output.write_string(text)
        }
      }
      Json::string(output.to_string())
    }
    "keys" => {
      require_arity(name, values.length(), 1)
      guard values[0] is Object(entries) else { return invalid_type(name) }
      state.add_results(entries.length())
      let keys : Array[Json] = Array(capacity=entries.length())
      entries.each((key, _) => keys.push(Json::string(key)))
      Json::array(keys)
    }
    "length" => {
      require_arity(name, values.length(), 1)
      function_length(values[0], state)
    }
    "max" => {
      require_arity(name, values.length(), 1)
      function_extreme(name, values[0], true, state)
    }
    "merge" => {
      require_min_arity(name, values.length(), 1)
      let first = values[0]
      guard first is Object(entries) else { return invalid_type(name) }
      let count = entries.length()
      let result = if count >= 8 &&
        entries.capacity() / 4 <= count &&
        count <= state.limits.max_steps - state.steps &&
        count <= state.limits.max_results - state.results {
        state.charge(count)
        state.add_results(count)
        entries.copy()
      } else {
        let copied : Map[String, Json] = Map([])
        entries.each((key, value) => {
          state.tick()
          state.add_results(1)
          copied[key] = value
        })
        copied
      }
      for i in 1..<values.length() {
        guard values[i] is Object(entries) else { return invalid_type(name) }
        let size = entries.length()
        if size >= 8 &&
          size <= state.limits.max_steps - state.steps &&
          size <= state.limits.max_results - state.results {
          let before = result.length()
          state.charge(size)
          entries.each((key, value) => result[key] = value)
          state.add_results(result.length() - before)
        } else {
          entries.each((key, value) => {
            state.tick()
            if !result.contains(key) {
              state.add_results(1)
            }
            result[key] = value
          })
        }
      }
      Json::object(result)
    }
    "min" => {
      require_arity(name, values.length(), 1)
      function_extreme(name, values[0], false, state)
    }
    "not_null" => {
      require_min_arity(name, values.length(), 1)
      for value in values {
        if !(value is Null) {
          return value
        }
      }
      Json::null()
    }
    "reverse" => {
      require_arity(name, values.length(), 1)
      match values[0] {
        Array(items) => {
          state.add_results(items.length())
          Json::array(items.rev())
        }
        String(text) => {
          state.charge(text.length())
          let reversed = StringBuilder(size_hint=text.length())
          let mut end = text.length()
          while end > 0 {
            let unit = text.unsafe_get(end - 1)
            if unit > 127 {
              break
            }
            reversed.write_char(unit.unsafe_to_char())
            end -= 1
          }
          if end > 0 {
            while end > 0 {
              end -= 1
              let unit = text.unsafe_get(end)
              let mut paired = false
              if unit.is_trailing_surrogate() && end > 0 {
                let lead = text.unsafe_get(end - 1)
                if lead.is_leading_surrogate() {
                  end -= 1
                  reversed.write_char(
                    (0x10000 +
                    ((lead.to_int() - 0xD800) << 10) +
                    (unit.to_int() - 0xDC00)).unsafe_to_char(),
                  )
                  paired = true
                }
              }
              if !paired {
                reversed.write_char(unit.unsafe_to_char())
              }
            }
          }
          Json::string(reversed.to_string())
        }
        _ => invalid_type(name)
      }
    }
    "sort" => {
      require_arity(name, values.length(), 1)
      function_sort(values[0], state)
    }
    "starts_with" => {
      require_arity(name, values.length(), 2)
      guard values[0] is String(subject) && values[1] is String(prefix) else {
        return invalid_type(name)
      }
      Json::boolean(subject.has_prefix(prefix))
    }
    "sum" => {
      require_arity(name, values.length(), 1)
      function_numeric_array(name, values[0], false, state)
    }
    "to_array" => {
      require_arity(name, values.length(), 1)
      match values[0] {
        Array(_) => values[0]
        value => {
          state.add_results(1)
          Json::array([value])
        }
      }
    }
    "to_number" => {
      require_arity(name, values.length(), 1)
      match values[0] {
        Number(_, ..) => values[0]
        String(text) => {
          let limit = text.length().min(state.limits.max_steps - state.steps)
          let mut i = 0
          while i < limit {
            let unit = text.unsafe_get(i)
            if !((unit >= 48 && unit <= 57) ||
              (unit == 32 || unit == 9 || unit == 10 || unit == 13) ||
              unit == 45 ||
              unit == 43 ||
              unit == 46 ||
              unit == 101 ||
              unit == 69) {
              state.charge(i + 1)
              return Json::null()
            }
            i += 1
          }
          state.charge(text.length())
          match parse_number_text(text) {
            Some(parsed) => parsed
            None => Json::null()
          }
        }
        _ => Json::null()
      }
    }
    "to_string" => {
      require_arity(name, values.length(), 1)
      match values[0] {
        String(_) => values[0]
        value => {
          let estimate = measure_json(value, false)
          state.charge(estimate.units)
          Json::string(value.stringify())
        }
      }
    }
    "type" => {
      require_arity(name, values.length(), 1)
      Json::string(json_type(values[0]))
    }
    "values" => {
      require_arity(name, values.length(), 1)
      guard values[0] is Object(entries) else { return invalid_type(name) }
      state.add_results(entries.length())
      let result : Array[Json] = Array(capacity=entries.length())
      entries.each((_, value) => result.push(value))
      Json::array(result)
    }
    _ => fail("unknown_function", 0, "unknown function: " + name)
  }
}
