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
        if left < middle &&
          (
            right >= end ||
            compare(source.unsafe_get(left), source.unsafe_get(right)) <= 0
          ) {
          target.unsafe_set(output, source.unsafe_get(left))
          left += 1
        } else {
          target.unsafe_set(output, source.unsafe_get(right))
          right += 1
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
