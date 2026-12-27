///|
priv struct EqualityArrayCursor {
  left : Array[Json]
  right : Array[Json]
  size : Int32
  mut index : Int32
}

///|
priv enum EqualityFrame {
  Arrays(EqualityArrayCursor)
  Objects(Iter[(String, Json)], Map[String, Json])
}

///|
fn json_equal(
  left : Json,
  right : Json,
  state : EvalState,
  stack~ : Array[EqualityFrame] = [],
) -> Bool raise JmesPathError {
  if !stack.is_empty() {
    stack.clear()
  }
  let max_steps = state.limits.max_steps
  compare~: for a = left, b = right {
    if 1 > max_steps - state.steps {
      fail("limit_exceeded", 0, "evaluation exceeds max_steps")
    }
    state.steps += 1
    match (a, b) {
      (Null, Null) | (True, True) | (False, False) => ()
      (Number(x, ..), Number(y, ..)) => if x != y { return false }
      (String(x), String(y)) => {
        let x_size = x.length()
        let y_size = y.length()
        let cost = if x_size > y_size { x_size } else { y_size }
        if cost > max_steps - state.steps {
          fail("limit_exceeded", 0, "evaluation exceeds max_steps")
        }
        state.steps += cost
        if x_size != y_size || x != y {
          return false
        }
      }
      (Array(x), Array(y)) => {
        let size = x.length()
        if size != y.length() {
          return false
        }
        if size == 1 {
          continue compare~ x.unsafe_get(0), y.unsafe_get(0)
        }
        if size > 0 {
          stack.push(Arrays({ left: x, right: y, size, index: 0, }))
        }
      }
      (Object(x), Object(y)) => {
        let size = x.length()
        if size != y.length() {
          return false
        }
        if size == 1 && x.iter().next() is Some((key, value)) {
          let cost = key.length()
          if cost > max_steps - state.steps {
            fail("limit_exceeded", 0, "evaluation exceeds max_steps")
          }
          state.steps += cost
          guard y.get(key) is Some(other_value) else { return false }
          continue compare~ value, other_value
        }
        if size > 0 {
          stack.push(Objects(x.iter(), y))
        }
      }
      _ => return false
    }
    while stack.length() > 0 {
      let top = stack.length() - 1
      match stack.unsafe_get(top) {
        Arrays(cursor) =>
          while cursor.index < cursor.size {
            let index = cursor.index
            cursor.index += 1
            let left_item = cursor.left.unsafe_get(index)
            let right_item = cursor.right.unsafe_get(index)
            if left_item is Number(x, ..) && right_item is Number(y, ..) {
              if 1 > max_steps - state.steps {
                fail("limit_exceeded", 0, "evaluation exceeds max_steps")
              }
              state.steps += 1
              if x != y {
                return false
              }
            } else {
              continue compare~ left_item, right_item
            }
          }
        Objects(entries, other) =>
          while entries.next() is Some((key, value)) {
            let cost = key.length()
            if cost > max_steps - state.steps {
              fail("limit_exceeded", 0, "evaluation exceeds max_steps")
            }
            state.steps += cost
            guard other.get(key) is Some(other_value) else { return false }
            if value is Number(x, ..) && other_value is Number(y, ..) {
              if 1 > max_steps - state.steps {
                fail("limit_exceeded", 0, "evaluation exceeds max_steps")
              }
              state.steps += 1
              if x != y {
                return false
              }
            } else {
              continue compare~ value, other_value
            }
          }
      }
      ignore(stack.pop())
    }
    break compare~
  }
  true
}
