///|
pub fn compile(
  source : String,
  limits~ : Limits = default_limits(),
) -> Compiled raise JmesPathError {
  validate_limits(limits)
  { source, expr: parse(source, limits), limits, }
}

///|
pub fn Compiled::search(
  self : Compiled,
  data : Json,
) -> Json raise JmesPathError {
  let result = self.evaluate_input(data)
  match self.expr {
    Current | Field(_) | Index(Current, _) | Index(Field(_), _) => ()
    Index(_, _)
    | Subexpression(_, _)
    | Pipe(_, _)
    | Slice(_, _, _, _)
    | ListWildcard(_)
    | ObjectWildcard(_)
    | Flatten(_)
    | Projection(_, _)
    | Filter(_, _) if selects_input_subtree(self.expr) => ()
    _ => measure_json(result, false) |> ignore
  }
  result
}

///|
fn selects_input_subtree(expr : Expr) -> Bool {
  match expr {
    Current | Field(_) => true
    Subexpression(left, right) | Pipe(left, right) =>
      selects_input_subtree(left) && selects_input_subtree(right)
    Index(base, _)
    | Slice(base, _, _, _)
    | ListWildcard(base)
    | ObjectWildcard(base)
    | Flatten(base) => selects_input_subtree(base)
    Projection(source, rhs) =>
      selects_input_subtree(source) && selects_input_subtree(rhs)
    Filter(source, _) => selects_input_subtree(source)
    _ => false
  }
}

///|
fn Compiled::evaluate_input(
  self : Compiled,
  data : Json,
) -> Json raise JmesPathError {
  measure_json(data, false) |> ignore
  let state = {
    limits: self.limits,
    steps: 0,
    results: 0,
    depth: 0,
    literal_copies: None,
  }
  evaluate(self.expr, data, state)
}

///|
pub fn search(
  expression : String,
  data : Json,
  limits~ : Limits = default_limits(),
) -> Json raise JmesPathError {
  compile(expression, limits~).search(data)
}

///|
pub fn search_json(
  expression : String,
  json_text : String,
  limits~ : Limits = default_limits(),
) -> Json raise JmesPathError {
  let data = parse_json_bounded(json_text)
  search(expression, data, limits~)
}

///|
fn batch_error(diagnostic : Diagnostic) -> Json {
  let message = if diagnostic.message.length() > 128 {
    diagnostic.message[:128].to_owned() + "..."
  } else {
    diagnostic.message
  }
  Json::object(
    Map([
      ("ok", Json::boolean(false)),
      (
        "error",
        Json::object(
          Map([
            ("code", Json::string(diagnostic.code)),
            ("offset", Json::number(diagnostic.offset.to_double())),
            ("message", Json::string(message)),
          ]),
        ),
      ),
    ]),
  )
}

///|
/// Runs independent queries from a JSON array of `{expression, data}` objects.
/// Errors are returned per item, so one invalid query or malformed request does
/// not abort the batch. The top-level input must still be an array.
pub fn search_batch(
  requests : Json,
  limits~ : Limits = default_limits(),
) -> Json raise JmesPathError {
  validate_limits(limits)
  guard requests is Array(items) else {
    fail("invalid_batch", 0, "batch input must be a JSON array")
  }
  let count = items.length()
  if count > 10000 {
    fail("limit_exceeded", 0, "batch exceeds 10000 requests")
  }
  let responses : Array[Json] = Array::make(count, Json::null())
  let mut response_index = 0
  let mut reusable : Compiled? = None
  let mut reusable_second : Compiled? = None
  let mut response_nodes = 0
  let mut response_units = 0
  let envelope_nodes = 2
  let envelope_units = 39
  for item in items {
    let response = match item {
      Object(request) =>
        match (request.get("expression"), request.get("data")) {
          (Some(String(expression)), Some(data)) =>
            try {
              let query = match reusable {
                Some(query) if query.source == expression => query
                _ =>
                  match reusable_second {
                    Some(query) if query.source == expression => {
                      reusable_second = reusable
                      reusable = Some(query)
                      query
                    }
                    _ => {
                      let query = compile(expression, limits~)
                      if expression.length() <= 1024 {
                        reusable_second = reusable
                        reusable = Some(query)
                      }
                      query
                    }
                  }
              }
              let result = query.evaluate_input(data)
              let size = measure_json(result, true, initial_depth=2) catch {
                JmesPathError(diagnostic) => {
                  measure_json(result, false) |> ignore
                  raise JmesPathError(diagnostic)
                }
              }
              let nodes = size.nodes + envelope_nodes
              let units = size.units + envelope_units
              if nodes > 1000000 {
                fail(
                  "limit_exceeded", 0, "JSON value exceeds 1000000 expanded nodes",
                )
              }
              let response = Json::object(
                Map([("ok", Json::boolean(true)), ("result", result)]),
              )
              if response_nodes + nodes > 500000 ||
                response_units + units > 8388608 {
                fail("limit_exceeded", 0, "batch response budget exhausted")
              }
              response_nodes += nodes
              response_units += units
              response
            } catch {
              JmesPathError(diagnostic) => batch_error(diagnostic)
            }
          _ =>
            batch_error({
              code: "invalid_batch",
              offset: 0,
              message: "each request needs string expression and data",
            })
        }
      _ =>
        batch_error({
          code: "invalid_batch",
          offset: 0,
          message: "each request needs string expression and data",
        })
    }
    responses.unsafe_set(response_index, response)
    response_index += 1
  }
  Json::array(responses)
}
