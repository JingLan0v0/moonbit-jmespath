///|
test "result measurement skip covers only input subtree selections" {
  let limits = default_limits()
  for
    source in [
      "@", "a.b", "items[*].name", "items[*][*].value", "items[?price >= `10`].name",
      "items[0:2]", "items[*]", "*.name", "items[][]", "a | b", "a[*] | b",
    ] {
    assert_true(selects_input_subtree(parse(source, limits)))
  }
  for
    source in [
      "map(&@, @)", "items[*].{x: @, y: @}", "items[*].length(@)", "[a, a]", "items[*] | {a: @}",
      "sort(items)",
    ] {
    assert_false(selects_input_subtree(parse(source, limits)))
  }
}
