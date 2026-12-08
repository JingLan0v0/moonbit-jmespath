///|
test "extreme expression references preserve exact work and stable ties" {
  let input = "[{\"id\":0,\"k\":2},{\"id\":1,\"k\":1},{\"id\":2,\"k\":1}]"
  assert_function_work("min_by(@, &k)", input, 10, "{\"id\":1,\"k\":1}")
  assert_function_work("max_by(@, &k)", input, 10, "{\"id\":0,\"k\":2}")
  let data = @json.parse(input)
  let query = @jmespath.compile("sort_by(@, &k)[*].id")
  assert_eq(query.search(data), @json.parse("[1,2,0]"))
  assert_eq(data, @json.parse(input))
  assert_eq(query.search(data), @json.parse("[1,2,0]"))
}
