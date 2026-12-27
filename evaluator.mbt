///|
priv struct EvalState {
  limits : Limits
  mut steps : Int32
  mut results : Int32
  mut depth : Int32
  mut literal_copies : Map[Int32, Json]?
}

///|
fn EvalState::tick(self : EvalState) -> Unit raise JmesPathError {
  self.charge(1)
}

///|
fn EvalState::charge(
  self : EvalState,
  count : Int32,
) -> Unit raise JmesPathError {
  if count > self.limits.max_steps - self.steps {
    fail("limit_exceeded", 0, "evaluation exceeds max_steps")
  }
  self.steps += count
}

///|
fn EvalState::add_results(
  self : EvalState,
  count : Int32,
) -> Unit raise JmesPathError {
  if count > self.limits.max_results - self.results {
    fail("limit_exceeded", 0, "evaluation exceeds max_results")
  }
  self.results += count
}

///|
fn copy_literal(value : Json, state : EvalState) -> Json raise JmesPathError {
  if 1 > state.limits.max_steps - state.steps {
    fail("limit_exceeded", 0, "evaluation exceeds max_steps")
  }
  state.steps += 1
  match value {
    Array(items) => {
      let copied : Array[Json] = []
      for item in items {
        match item {
          Array(_) | Object(_) => copied.push(copy_literal(item, state))
          _ => {
            if 1 > state.limits.max_steps - state.steps {
              fail("limit_exceeded", 0, "evaluation exceeds max_steps")
            }
            state.steps += 1
            copied.push(item)
          }
        }
      }
      Json::array(copied)
    }
    Object(entries) => {
      let copied : Map[String, Json] = Map([])
      for key, item in entries {
        match item {
          Array(_) | Object(_) => copied[key] = copy_literal(item, state)
          _ => {
            state.tick()
            copied[key] = item
          }
        }
      }
      Json::object(copied)
    }
    _ => value
  }
}

///|
fn EvalState::container_literal(
  self : EvalState,
  offset : Int32,
  value : Json,
) -> Json raise JmesPathError {
  let copies = match self.literal_copies {
    Some(copies) => copies
    None => {
      let copies = Map([])
      self.literal_copies = Some(copies)
      copies
    }
  }
  match copies.get(offset) {
    Some(copied) => copied
    None => {
      let copied = copy_literal(value, self)
      copies[offset] = copied
      copied
    }
  }
}

///|
fn truthy(value : Json) -> Bool {
  match value {
    Null | False | String("") => false
    Array(items) => !items.is_empty()
    Object(entries) => !entries.is_empty()
    _ => true
  }
}

///|
fn json_bool(value : Bool) -> Json {
  Json::boolean(value)
}

///|
fn normalize_positive(value : Int32?, length : Int32, default : Int32) -> Int32 {
  let mut result = value.unwrap_or(default)
  if result < 0 {
    result += length
  }
  if result < 0 {
    0
  } else if result > length {
    length
  } else {
    result
  }
}

///|
fn slice_array(
  items : Array[Json],
  start : Int32?,
  stop : Int32?,
  step : Int32?,
  state : EvalState,
) -> Array[Json] raise JmesPathError {
  let stride = step.unwrap_or(1)
  if stride == 0 {
    fail("invalid_value", 0, "slice step cannot be zero")
  }
  let length = items.length()
  if stride > 0 {
    let first = normalize_positive(start, length, 0)
    let last = normalize_positive(stop, length, length)
    let count = if last > first { (last - first - 1) / stride + 1 } else { 0 }
    let remaining = state.limits.max_results - state.results
    let capacity = if count < remaining { count } else { remaining }
    let result : Array[Json] = Array(capacity~)
    let mut i = first
    if count <= state.limits.max_results - state.results {
      state.add_results(count)
      while i < last {
        result.push(items.unsafe_get(i))
        if stride > last - 1 - i {
          break
        }
        i += stride
      }
    } else {
      while i < last {
        state.add_results(1)
        result.push(items.unsafe_get(i))
        if stride > last - 1 - i {
          break
        }
        i += stride
      }
    }
    return result
  } else {
    let mut first = match start {
      None => length - 1
      Some(value) => if value < 0 { value + length } else { value }
    }
    let last = match stop {
      None => -1
      Some(value) => if value < 0 { value + length } else { value }
    }
    if first >= length {
      first = length - 1
    }
    if first < -1 {
      first = -1
    }
    let mut end = last
    if end >= length {
      end = length - 1
    }
    if end < -1 {
      end = -1
    }
    let count = if first > end {
      ((first.to_int64() - end.to_int64() - 1L) / (0L - stride.to_int64())).to_int() +
      1
    } else {
      0
    }
    let remaining = state.limits.max_results - state.results
    let capacity = if count < remaining { count } else { remaining }
    let result : Array[Json] = Array(capacity~)
    let mut i = first
    if count <= state.limits.max_results - state.results {
      state.add_results(count)
      while i > end {
        result.push(items.unsafe_get(i))
        i += stride
      }
    } else {
      while i > end {
        state.add_results(1)
        result.push(items.unsafe_get(i))
        i += stride
      }
    }
    return result
  }
}

///|
fn evaluate(
  expr : Expr,
  data : Json,
  state : EvalState,
) -> Json raise JmesPathError {
  if state.depth == 128 {
    fail("limit_exceeded", 0, "evaluation exceeds call depth 128")
  }
  if 1 > state.limits.max_steps - state.steps {
    fail("limit_exceeded", 0, "evaluation exceeds max_steps")
  }
  state.steps += 1
  state.depth += 1
  let result = match expr {
    Current => data
    Field(name) =>
      match data {
        Object(entries) =>
          match entries.get(name) {
            Some(value) => value
            None => Json::null()
          }
        _ => Json::null()
      }
    Literal(value) => value
    ContainerLiteral(offset, value) => state.container_literal(offset, value)
    Subexpression(left, right) => {
      let value = evaluate(left, data, state)
      evaluate(right, value, state)
    }
    Index(base, index) =>
      match evaluate(base, data, state) {
        Array(items) => {
          let count = items.length()
          let resolved = if index < 0 { count + index } else { index }
          if resolved < 0 || resolved >= count {
            Json::null()
          } else {
            items.unsafe_get(resolved)
          }
        }
        _ => Json::null()
      }
    Slice(base, start, stop, step) =>
      match evaluate(base, data, state) {
        Array(items) =>
          Json::array(slice_array(items, start, stop, step, state))
        _ => Json::null()
      }
    ListWildcard(base) =>
      match evaluate(base, data, state) {
        Array(items) => Json::array(items)
        _ => Json::null()
      }
    ObjectWildcard(base) =>
      match evaluate(base, data, state) {
        Object(entries) => {
          let remaining = state.limits.max_results - state.results
          let count = entries.length()
          let capacity = count.min(remaining)
          let values : Array[Json] = Array(capacity~)
          if count <= remaining {
            state.add_results(count)
            for _, value in entries {
              values.push(value)
            }
          } else {
            for _, value in entries {
              state.add_results(1)
              values.push(value)
            }
          }
          Json::array(values)
        }
        _ => Json::null()
      }
    Flatten(base) =>
      match evaluate(base, data, state) {
        Array(items) => {
          let flattened : Array[Json] = []
          for item in items {
            match item {
              Array(children) =>
                for child in children {
                  if 1 > state.limits.max_results - state.results {
                    fail("limit_exceeded", 0, "evaluation exceeds max_results")
                  }
                  state.results += 1
                  flattened.push(child)
                }
              _ => {
                state.add_results(1)
                flattened.push(item)
              }
            }
          }
          Json::array(flattened)
        }
        _ => Json::null()
      }
    Projection(source, rhs) =>
      match evaluate(source, data, state) {
        Array(items) => {
          let projected : Array[Json] = []
          let count = items.length()
          let available = state.limits.max_steps - state.steps
          if rhs is Subexpression(Current, Field(key)) &&
            state.depth <= 126 &&
            count <= available / 3 {
            let cost = count * 3
            if cost > state.limits.max_steps - state.steps {
              fail("limit_exceeded", 0, "evaluation exceeds max_steps")
            }
            state.steps += cost
            let max_results = state.limits.max_results
            let mut results = state.results
            for item in items {
              if item is Object(fields) &&
                fields.get(key) is Some(value) &&
                !(value is Null) {
                if results >= max_results {
                  state.results = results
                  fail("limit_exceeded", 0, "evaluation exceeds max_results")
                }
                results += 1
                projected.push(value)
              }
            }
            state.results = results
          } else if rhs
            is Subexpression(
              Subexpression(Current, Field(parent)),
              Field(child)
            ) &&
            state.depth <= 125 &&
            count <= available / 5 {
            state.charge(count * 5)
            let max_results = state.limits.max_results
            let mut results = state.results
            let mut index = 0
            while index < count {
              let item = items.unsafe_get(index)
              index += 1
              if item is Object(fields) &&
                fields.get(parent) is Some(Object(nested)) &&
                nested.get(child) is Some(value) &&
                !(value is Null) {
                if results >= max_results {
                  state.results = results
                  fail("limit_exceeded", 0, "evaluation exceeds max_results")
                }
                results += 1
                projected.push(value)
              }
            }
            state.results = results
          } else if rhs is Current && state.depth < 128 && count <= available {
            state.charge(count)
            let max_results = state.limits.max_results
            let mut results = state.results
            for value in items {
              if !(value is Null) {
                if results >= max_results {
                  state.results = results
                  fail("limit_exceeded", 0, "evaluation exceeds max_results")
                }
                results += 1
                projected.push(value)
              }
            }
            state.results = results
          } else {
            for item in items {
              let value = evaluate(rhs, item, state)
              if !(value is Null) {
                if 1 > state.limits.max_results - state.results {
                  fail("limit_exceeded", 0, "evaluation exceeds max_results")
                }
                state.results += 1
                projected.push(value)
              }
            }
          }
          Json::array(projected)
        }
        _ => Json::null()
      }
    Filter(source, condition) =>
      match evaluate(source, data, state) {
        Array(items) => {
          let selected : Array[Json] = []
          let count = items.length()
          if condition is Field(key) &&
            state.depth < 128 &&
            count <= state.limits.max_steps - state.steps {
            if count > state.limits.max_steps - state.steps {
              fail("limit_exceeded", 0, "evaluation exceeds max_steps")
            }
            state.steps += count
            let max_results = state.limits.max_results
            let mut results = state.results
            for item in items {
              if item is Object(fields) &&
                fields.get(key) is Some(value) &&
                truthy(value) {
                if results >= max_results {
                  state.results = results
                  fail("limit_exceeded", 0, "evaluation exceeds max_results")
                }
                results += 1
                selected.push(item)
              }
            }
            state.results = results
          } else if condition
            is Compare(op, Field(key), Literal(Number(bound, ..))) &&
            op != Eq &&
            op != Ne &&
            bound.is_finite() &&
            state.depth <= 126 &&
            count <= (state.limits.max_steps - state.steps) / 3 {
            state.charge(count * 3)
            let max_results = state.limits.max_results
            let mut results = state.results
            let less = op == Lt || op == Le
            let strict = op == Lt || op == Gt
            for item in items {
              if item is Object(fields) &&
                fields.get(key) is Some(Number(value, ..)) &&
                (if less {
                  if strict {
                    value < bound
                  } else {
                    value <= bound
                  }
                } else if strict {
                  value > bound
                } else {
                  value >= bound
                }) {
                if results >= max_results {
                  state.results = results
                  fail("limit_exceeded", 0, "evaluation exceeds max_results")
                }
                results += 1
                selected.push(item)
              }
            }
            state.results = results
          } else {
            for item in items {
              if truthy(evaluate(condition, item, state)) {
                if 1 > state.limits.max_results - state.results {
                  fail("limit_exceeded", 0, "evaluation exceeds max_results")
                }
                state.results += 1
                selected.push(item)
              }
            }
          }
          Json::array(selected)
        }
        _ => Json::null()
      }
    Pipe(left, right) => evaluate(right, evaluate(left, data, state), state)
    Or(left, right) => {
      let value = evaluate(left, data, state)
      if truthy(value) {
        value
      } else {
        evaluate(right, data, state)
      }
    }
    And(left, right) => {
      let value = evaluate(left, data, state)
      if truthy(value) {
        evaluate(right, data, state)
      } else {
        value
      }
    }
    Not(value) => json_bool(!truthy(evaluate(value, data, state)))
    Compare(op, left, right) => {
      let left_value = evaluate(left, data, state)
      let right_value = evaluate(right, data, state)
      match op {
        Eq => Json::boolean(json_equal(left_value, right_value, state))
        Ne => Json::boolean(!json_equal(left_value, right_value, state))
        Lt | Le | Gt | Ge =>
          match (left_value, right_value) {
            (Number(a, ..), Number(b, ..)) =>
              Json::boolean(
                if op == Lt {
                  a < b
                } else if op == Le {
                  a <= b
                } else if op == Gt {
                  a > b
                } else {
                  a >= b
                },
              )
            _ => Json::null()
          }
      }
    }
    MultiList(_) | MultiHash(_) if data is Null => Json::null()
    MultiList(items) => {
      let values : Array[Json] = []
      for item in items {
        let value = evaluate(item, data, state)
        state.add_results(1)
        values.push(value)
      }
      Json::array(values)
    }
    MultiHash(entries) => {
      let capacity = entries
        .length()
        .min(state.limits.max_results - state.results)
        .min(state.limits.max_steps - state.steps)
      let values : Map[String, Json] = Map([], capacity~)
      for entry in entries {
        let (key, item) = entry
        if !values.contains(key) {
          if 1 > state.limits.max_results - state.results {
            fail("limit_exceeded", 0, "evaluation exceeds max_results")
          }
          state.results += 1
        }
        values[key] = evaluate(item, data, state)
      }
      Json::object(values)
    }
    Function(name, args, offset) =>
      evaluate_function(name, args, data, state) catch {
        JmesPathError(diagnostic) => {
          if diagnostic.offset == 0 &&
            (
              diagnostic.code == "invalid_type" ||
              diagnostic.code == "invalid_arity" ||
              diagnostic.code == "unknown_function" ||
              diagnostic.code == "limit_exceeded"
            ) {
            raise JmesPathError({ ..diagnostic, offset, })
          }
          raise JmesPathError(diagnostic)
        }
      }
    ExpressionRef(_) =>
      fail(
        "invalid_type", 0, "expression references are only valid as function arguments",
      )
  }
  if result is Number(number, ..) && !number.is_finite() {
    fail("invalid_value", 0, "non-finite numbers cannot be represented as JSON")
  }
  state.depth -= 1
  result
}
