///|
fn bounded_sort_numeric(
  items : Array[Json],
  keys : Array[Json],
  state : EvalState,
) -> Array[Json] raise JmesPathError {
  let length = items.length()
  state.charge(length * 2)
  if length <= 1 {
    return items.copy()
  }
  if length == 2 {
    state.charge(length)
    state.tick()
    let left = match keys.unsafe_get(0) {
      Number(value, ..) => value
      _ => 0.0
    }
    let right = match keys.unsafe_get(1) {
      Number(value, ..) => value
      _ => 0.0
    }
    return if left > right {
      [items.unsafe_get(1), items.unsafe_get(0)]
    } else {
      items.copy()
    }
  }
  let mut source_keys : Array[Double] = Array(capacity=length)
  let mut key_index = 0
  while key_index + 1 < length {
    source_keys.push(
      match keys.unsafe_get(key_index) {
        Number(value, ..) => value
        _ => 0.0
      },
    )
    source_keys.push(
      match keys.unsafe_get(key_index + 1) {
        Number(value, ..) => value
        _ => 0.0
      },
    )
    key_index += 2
  }
  if key_index < length {
    source_keys.push(
      match keys.unsafe_get(key_index) {
        Number(value, ..) => value
        _ => 0.0
      },
    )
  }
  let mut target_keys : Array[Double] = Array::make(length, 0.0)
  let mut source = items.copy()
  let mut target = items.copy()
  let mut width = 1
  let max_steps = state.limits.max_steps
  let mut steps = state.steps
  while width < length {
    if length > max_steps - steps {
      state.steps = steps
      fail("limit_exceeded", 0, "evaluation exceeds max_steps")
    }
    steps += length
    let mut start = 0
    while start < length {
      let middle = (start + width).min(length)
      let end = (middle + width).min(length)
      let mut left = start
      let mut right = middle
      let mut output = start
      let mut left_key = source_keys.unsafe_get(left)
      let mut right_key = if right < end {
        source_keys.unsafe_get(right)
      } else {
        0.0
      }
      while left < middle && right < end {
        if steps >= max_steps {
          state.steps = steps
          fail("limit_exceeded", 0, "evaluation exceeds max_steps")
        }
        steps += 1
        if left_key > right_key {
          target_keys.unsafe_set(output, right_key)
          target.unsafe_set(output, source.unsafe_get(right))
          right += 1
          if right < end {
            right_key = source_keys.unsafe_get(right)
          }
        } else {
          target_keys.unsafe_set(output, left_key)
          target.unsafe_set(output, source.unsafe_get(left))
          left += 1
          if left < middle {
            left_key = source_keys.unsafe_get(left)
          }
        }
        output += 1
      }
      while left < middle {
        let tail_left_key = source_keys.unsafe_get(left)
        target_keys.unsafe_set(output, tail_left_key)
        target.unsafe_set(output, source.unsafe_get(left))
        left += 1
        output += 1
      }
      while right < end {
        let tail_right_key = source_keys.unsafe_get(right)
        target_keys.unsafe_set(output, tail_right_key)
        target.unsafe_set(output, source.unsafe_get(right))
        right += 1
        output += 1
      }
      start = end
    }
    let previous_keys = source_keys
    source_keys = target_keys
    target_keys = previous_keys
    let previous = source
    source = target
    target = previous
    width *= 2
  }
  state.steps = steps
  source
}

///|
fn compare_string_values(
  left : String,
  right : String,
  state : EvalState,
) -> Int32 raise JmesPathError {
  state.tick()
  let limit = left
    .length()
    .min(right.length())
    .min(state.limits.max_steps - state.steps)
  let mut index = 0
  while index < limit {
    let x = left.unsafe_get(index)
    let y = right.unsafe_get(index)
    if x != y {
      if x < 0xd800 && y < 0xd800 {
        state.charge(index + 1)
        return if x < y { -1 } else { 1 }
      }
      break
    }
    if x >= 0xd800 {
      break
    }
    index += 1
  }
  if index == limit {
    state.charge(index + 1)
    let left_length = left.length()
    let right_length = right.length()
    return if left_length < right_length {
      -1
    } else if left_length > right_length {
      1
    } else {
      0
    }
  }
  if index > 0 {
    state.charge(index)
  }
  let left_tail = left.unsafe_view(start=index, end=left.length())
  let right_tail = right.unsafe_view(start=index, end=right.length())
  let left_chars = left_tail.iter()
  let right_chars = right_tail.iter()
  while true {
    state.tick()
    match (left_chars.next(), right_chars.next()) {
      (None, None) => return 0
      (None, Some(_)) => return -1
      (Some(_), None) => return 1
      (Some(x), Some(y)) => {
        if x.to_int() < y.to_int() {
          return -1
        }
        if x.to_int() > y.to_int() {
          return 1
        }
      }
    }
  } nobreak {
    0
  }
}

///|
fn bounded_sort_strings(
  items : Array[Json],
  keys : Array[Json],
  state : EvalState,
) -> Array[Json] raise JmesPathError {
  let length = items.length()
  state.charge(length * 2)
  if length <= 1 {
    return items.copy()
  }
  if length == 2 {
    state.charge(length)
    let left = match keys.unsafe_get(0) {
      String(text) => text
      _ => ""
    }
    let right = match keys.unsafe_get(1) {
      String(text) => text
      _ => ""
    }
    return if compare_string_values(left, right, state) <= 0 {
      items.copy()
    } else {
      [items.unsafe_get(1), items.unsafe_get(0)]
    }
  }
  let source_keys : Array[String] = Array(capacity=length)
  for key in keys {
    source_keys.push(
      match key {
        String(text) => text
        _ => ""
      },
    )
  }
  let mut source = Array::makei(length, index => index)
  let mut target = source.copy()
  let mut width = 1
  while width < length {
    state.charge(length)
    let mut start = 0
    while start < length {
      let middle = (start + width).min(length)
      let end = (middle + width).min(length)
      let mut left = start
      let mut right = middle
      let mut output = start
      while left < middle && right < end {
        let left_index = source.unsafe_get(left)
        let right_index = source.unsafe_get(right)
        let order = compare_string_values(
          source_keys.unsafe_get(left_index),
          source_keys.unsafe_get(right_index),
          state,
        )
        if order <= 0 {
          target.unsafe_set(output, left_index)
          left += 1
        } else {
          target.unsafe_set(output, right_index)
          right += 1
        }
        output += 1
      }
      while left < middle {
        target.unsafe_set(output, source.unsafe_get(left))
        left += 1
        output += 1
      }
      while right < end {
        target.unsafe_set(output, source.unsafe_get(right))
        right += 1
        output += 1
      }
      start = end
    }
    let previous = source
    source = target
    target = previous
    width *= 2
  }
  let sorted : Array[Json] = Array(capacity=length)
  for index in source {
    sorted.push(items.unsafe_get(index))
  }
  sorted
}
