///|
test "batch result checks prefer compact errors and isolate envelope failures" {
  let mut deep = Json::null()
  for _ in 0..<255 {
    deep = Json::array([deep])
  }
  let requests = Json::array([
    batch_request("[@, @]", Json::string("x".repeat(8388605))),
    batch_request("@", deep),
    batch_request("@", Json::boolean(true)),
  ])
  guard @jmespath.search_batch(requests) is Array(items) else {
    fail("expected array")
  }
  assert_eq(
    @jmespath.search("error.message", items[0]),
    Json::string("JSON output estimate exceeds 16 Mi UTF-16 units"),
  )
  assert_eq(
    @jmespath.search("error.message", items[1]),
    Json::string("JSON value exceeds depth 256"),
  )
  assert_eq(@jmespath.search("result", items[2]), Json::boolean(true))
}

///|
fn batch_request(expression : String, data : Json) -> Json {
  Json::object(Map([("expression", Json::string(expression)), ("data", data)]))
}

///|
fn assert_batch_budget_error(reply : Json) -> Unit raise {
  assert_eq(@jmespath.search("ok", reply), Json::boolean(false))
  assert_eq(
    @jmespath.search("error.code", reply),
    Json::string("limit_exceeded"),
  )
  assert_eq(
    @jmespath.search("error.message", reply),
    Json::string("batch response budget exhausted"),
  )
}

///|
test "batch output size counts escaped keys and shared results at the exact limit" {
  let key = "月😀\"/\\\u0000".repeat(64)
  let half_text = "x".repeat(4194304 - 1028)
  let object = Json::object(Map([(key, Json::string(half_text))]))
  for adjustment in [-1, 0, 1] {
    let second = if adjustment == 0 {
      object
    } else {
      let text = "x".repeat(4194304 - 1028 + adjustment)
      Json::object(Map([(key, Json::string(text))]))
    }
    let requests = Json::array([
      batch_request("@", object),
      batch_request("length()", Json::null()),
      batch_request("@", second),
      batch_request("@", Json::null()),
    ])
    guard @jmespath.search_batch(requests) is Array(replies) else {
      fail("expected batch responses")
    }
    assert_eq(replies.length(), 4)
    assert_eq(@jmespath.search("ok", replies[0]), Json::boolean(true))
    assert_eq(@jmespath.search("result", replies[0]), object)
    assert_eq(
      @jmespath.search("error.code", replies[1]),
      Json::string("invalid_arity"),
    )
    if adjustment <= 0 {
      assert_eq(@jmespath.search("ok", replies[2]), Json::boolean(true))
      assert_eq(@jmespath.search("result", replies[2]), second)
      assert_batch_budget_error(replies[3])
    } else {
      assert_batch_budget_error(replies[2])
      assert_eq(
        replies[3],
        Json::object(
          Map([("ok", Json::boolean(true)), ("result", Json::null())]),
        ),
      )
    }
    if adjustment == 0 {
      for pretty in [false, true] {
        @jmespath.stringify_bounded(Json::array(replies), pretty~) |> ignore
      }
    }
  }
}

///|
test "batch expanded-node budget counts repeated arrays and recovers after rejection" {
  let half_items = Array::make(250000 - 3, Json::null())
  let shared = Json::array(half_items)
  for adjustment in [-1, 0, 1] {
    let second = if adjustment == 0 {
      shared
    } else {
      Json::array(Array::make(250000 - 3 + adjustment, Json::null()))
    }
    let requests = Json::array([
      batch_request("@", shared),
      batch_request("length()", Json::null()),
      batch_request("@", second),
      batch_request("@", Json::null()),
    ])
    guard @jmespath.search_batch(requests) is Array(replies) else {
      fail("expected batch responses")
    }
    assert_eq(replies.length(), 4)
    assert_eq(@jmespath.search("ok", replies[0]), Json::boolean(true))
    assert_eq(
      @jmespath.search("length(result)", replies[0]),
      Json::number(249997.0),
    )
    assert_eq(
      @jmespath.search("error.code", replies[1]),
      Json::string("invalid_arity"),
    )
    if adjustment <= 0 {
      assert_eq(@jmespath.search("ok", replies[2]), Json::boolean(true))
      assert_eq(
        @jmespath.search("length(result)", replies[2]),
        Json::number((249997 + adjustment).to_double()),
      )
      assert_batch_budget_error(replies[3])
    } else {
      assert_batch_budget_error(replies[2])
      assert_eq(
        replies[3],
        Json::object(
          Map([("ok", Json::boolean(true)), ("result", Json::null())]),
        ),
      )
    }
    if adjustment == 0 {
      for pretty in [false, true] {
        @jmespath.stringify_bounded(Json::array(replies), pretty~) |> ignore
      }
    }
  }
}

///|
test "maximum batch keeps bounded errors printable after success size budget is full" {
  let key = "月😀\"/\\\u0000".repeat(64)
  let object = Json::object(
    Map([(key, Json::string("x".repeat(4194304 - 1028)))]),
  )
  let missing_name = "f".repeat(200)
  let invalid = batch_request(missing_name + "()", Json::null())
  let requests = [batch_request("@", object), batch_request("@", object)]
  for _ in 0..<9998 {
    requests.push(invalid)
  }
  guard @jmespath.search_batch(Json::array(requests)) is Array(replies) else {
    fail("expected batch responses")
  }
  assert_eq(replies.length(), 10000)
  for i in 0..<2 {
    assert_eq(@jmespath.search("ok", replies[i]), Json::boolean(true))
  }
  let expected_message = "unknown function: " + "f".repeat(110) + "..."
  for i in 2..<replies.length() {
    guard replies[i] is Object(response) &&
      response.get("ok") is Some(False) &&
      response.get("error") is Some(Object(error)) else {
      fail("expected structured error")
    }
    assert_eq(error.get("code"), Some(Json::string("unknown_function")))
    assert_eq(error.get("message"), Some(Json::string(expected_message)))
  }
  for pretty in [false, true] {
    let output = @jmespath.stringify_bounded(Json::array(replies), pretty~)
    assert_true(output.length() > 8388608)
    assert_true(output.length() <= 16777216)
  }
}
