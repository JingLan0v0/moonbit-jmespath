///|
test "projection and filter keep empty results with zero result budget" {
  let data = @json.parse("{\"items\":[{\"id\":1},{\"id\":2}]}")
  let limits = { ..@jmespath.default_limits(), max_results: 0, }
  assert_eq(
    @jmespath.search("items[*].missing", data, limits~),
    @json.parse("[]"),
  )
  assert_eq(@jmespath.search("items[?flag]", data, limits~), @json.parse("[]"))
  assert_eq(
    @jmespath.search("items[?id > `10`]", data, limits~),
    @json.parse("[]"),
  )
}

///|
test "projection and filter preserve step and result limits on large inputs" {
  let items = Array::makei(64, i => {
    Json::object(Map([("id", Json::number(i.to_double()))]))
  })
  let data = Json::object(Map([("items", Json::array(items))]))
  let step_limits = { ..@jmespath.default_limits(), max_steps: 10, }
  for source in ["items[*].id", "items[?id >= `0`]"] {
    let step_error = try {
      @jmespath.search(source, data, limits=step_limits) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.message))
    }
    assert_eq(
      step_error,
      Some(("limit_exceeded", "evaluation exceeds max_steps")),
    )
  }
  let result_limits = { ..@jmespath.default_limits(), max_results: 10, }
  for source in ["items[*].id", "items[?id >= `0`]"] {
    let result_error = try {
      @jmespath.search(source, data, limits=result_limits) |> ignore
      None
    } catch {
      @jmespath.JmesPathError(d) => Some((d.code, d.message))
    }
    assert_eq(
      result_error,
      Some(("limit_exceeded", "evaluation exceeds max_results")),
    )
  }
}

///|
test "projection and filter keep unicode keys and values" {
  let data = @json.parse(
    "{\"项目\":[{\"名称\":\"机器人\",\"标签\":[\"甲\"]},{\"名称\":\"咖啡\",\"标签\":[]}]}",
  )
  assert_eq(
    @jmespath.search("\"项目\"[*].\"名称\"", data),
    @json.parse("[\"机器人\",\"咖啡\"]"),
  )
  assert_eq(
    @jmespath.search("\"项目\"[?\"标签\"].\"名称\"", data),
    @json.parse("[\"机器人\"]"),
  )
  assert_eq(
    @jmespath.search("\"项目\"[?\"名称\" == `\"咖啡\"`].\"名称\"", data),
    @json.parse("[\"咖啡\"]"),
  )
}

///|
test "projection and filter keep nested and wide object results" {
  let nested = @json.parse(
    "[[{\"value\":1},{\"value\":2}],[{\"other\":3},{\"value\":4}]]",
  )
  assert_eq(
    @jmespath.search("[*][*].value", nested),
    @json.parse("[[1,2],[4]]"),
  )
  let wide : Map[String, Json] = Map([])
  for i in 0..<48 {
    wide["k" + i.to_string()] = Json::object(
      Map([("name", Json::string("v" + i.to_string()))]),
    )
  }
  let wide_json = Json::object(wide)
  assert_eq(
    @jmespath.search("*.name", wide_json),
    Json::array(Array::makei(48, i => Json::string("v" + i.to_string()))),
  )
  let rows = Array::makei(48, i => {
    Json::object(
      Map([
        ("name", Json::string("v" + i.to_string())),
        ("keep", Json::boolean(i % 2 == 0)),
      ]),
    )
  })
  let rows_json = Json::array(rows)
  let names = Json::array(
    Array::makei(48, i => Json::string("v" + i.to_string())),
  )
  assert_eq(@jmespath.search("[*].name", rows_json), names)
  assert_eq(
    @jmespath.search("[?keep].name", rows_json),
    Json::array(Array::makei(24, i => Json::string("v" + (i * 2).to_string()))),
  )
}
