///|
extern "js" fn read_fixture() -> String =
  #|() => {
  #|  const fs = require('node:fs');
  #|  const cap = 1024 * 1024;
  #|  const buffer = Buffer.alloc(cap + 1);
  #|  let size = 0;
  #|  while (size <= cap) {
  #|    const count = fs.readSync(0, buffer, size, buffer.length - size, null);
  #|    if (count === 0) break;
  #|    size += count;
  #|    if (size > cap) throw new Error('budget fixture exceeds 1 MiB');
  #|  }
  #|  return new TextDecoder('utf-8', {fatal: true}).decode(buffer.subarray(0, size));
  #|}

///|
fn main raise {
  let fixture : @json.Json = @jmespath.parse_json_bounded(read_fixture())
  guard fixture is Object(fields) else {
    fail("expected budget fixture object")
  }
  guard fields.get("budget") is Some(Number(number, ..)) &&
    number >= 1.0 &&
    number <= 1000000.0 else {
    fail("invalid fixture budget")
  }
  let steps = number.to_int()
  assert_eq(steps.to_double(), number)
  guard fields.get("requests") is Some(Array(requests)) &&
    requests.length() <= 250 else {
    fail("invalid fixture requests")
  }
  let limits = { ..@jmespath.default_limits(), max_steps: steps, }
  println(
    @jmespath.stringify_bounded(
      @jmespath.search_batch(Json::array(requests), limits~),
    ),
  )
}
