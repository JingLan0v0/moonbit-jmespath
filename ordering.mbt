///|
fn[T] bounded_sort(
  items : Array[T],
  compare : (T, T) -> Int32 raise JmesPathError,
  state : EvalState,
) -> Array[T] raise JmesPathError {
  let length = items.length()
  state.charge(length * 2)
  if length <= 1 {
    return items.copy()
  }
  let mut source = items.copy()
  let mut target = items.copy()
  let mut width = 1
  while width < length {
    state.charge(length)
    let mut start = 0
    while start < length {
      let middle = (start + width).min(length)
      let end = (middle + width).min(length)
      let mut left = start
      let mut right = middle
      for output in start..<end {
        if left >= middle {
          let chosen = source.unsafe_get(right)
          target.unsafe_set(output, chosen)
          right += 1
        } else if right >= end {
          let chosen = source.unsafe_get(left)
          target.unsafe_set(output, chosen)
          left += 1
        } else {
          let left_value = source.unsafe_get(left)
          let right_value = source.unsafe_get(right)
          if compare(left_value, right_value) <= 0 {
            target.unsafe_set(output, left_value)
            left += 1
          } else {
            target.unsafe_set(output, right_value)
            right += 1
          }
        }
      }
      start = end
    }
    let previous = source
    source = target
    target = previous
    width *= 2
  }
  source
}
