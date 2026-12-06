///|
extern "js" fn selected_case() -> String =
  #|() => process.env.MOONJMES_BENCH_CASE ?? ""

///|
extern "js" fn clock_ms() -> Double =
  #|() => performance.now()

///|
extern "js" fn peak_rss_kib() -> Double =
  #|() => process.resourceUsage().maxRSS

///|
priv struct BenchCase {
  input_size : Int32
  input_unit : String
  iterations : Int32
  expected : Int32
  run : () -> Int32 raise
}

///|
let case_names : Array[String] = [
  "compile-small", "compile-large", "compiled-filter", "sort-large", "long-string",
  "validate-wide-array", "validate-wide-object", "serialize-wide-object", "serialize-large",
  "serialize-number-repr", "compile-batch", "batch-repeated", "batch-distinct", "batch-large",
  "map-flat", "map-nested", "projection-nested", "map-zero-budget", "map-reference-error",
  "equality-array", "equality-object", "equality-first-mismatch", "equality-last-mismatch",
  "equality-nested", "contains-scalar-missing", "contains-empty", "contains-array-first",
  "contains-array-last", "contains-array-missing", "contains-object-last", "contains-deep-missing",
  "contains-deep-first", "contains-deep-validate", "equality-singleton", "equality-singleton-object",
  "contains-deep-object-missing", "contains-deep-object-first", "contains-deep-object-validate",
  "contains-singleton-key-missing", "equality-empty-objects", "equality-empty-one",
  "equality-object-first-missing", "to-number-short", "to-number-overflow", "to-number-cancelled-exponent",
  "to-number-long-significand", "to-number-split-significand", "to-number-integer-significand",
  "join-many-short", "join-unicode", "join-large-parts", "join-empty", "to-string-object",
  "to-string-string",
]

///|
fn array_count(value : Json) -> Int32 {
  guard value is Array(items) else { panic() }
  items.length()
}

///|
fn string_units(value : Json) -> Int32 {
  guard value is String(text) else { panic() }
  text.length()
}

///|
fn batch_expression(index : Int32) -> String {
  let padded = "0000" + index.to_string()
  let field = padded[padded.length() - 4:].to_owned()
  "not_null(missing" + field + ", value)"
}

///|
fn make_batch(size : Int32, distinct : Bool) -> BenchCase raise {
  let data = @json.parse("{\"value\":\"ok\"}")
  let requests = Json::array(
    Array::makei(size, i => {
      let index = if distinct { i } else { 0 }
      Json::object(
        Map([
          ("expression", Json::string(batch_expression(index))),
          ("data", data),
        ]),
      )
    }),
  )
  let result = @jmes.search_batch(requests)
  guard result is Array(items) else { fail("expected batch result array") }
  let expected = @json.parse("{\"ok\":true,\"result\":\"ok\"}")
  assert_eq(items.length(), size)
  for item in items {
    assert_eq(item, expected)
  }
  {
    input_size: size,
    input_unit: "requests",
    iterations: if size > 512 {
      1
    } else {
      4
    },
    expected: size,
    run: () => array_count(@jmes.search_batch(requests)),
  }
}

///|
fn make_case(name : String) -> BenchCase raise {
  let filter = "items[?price >= `10`].name"
  match name {
    "compile-small" | "compile-large" => {
      let source = if name == "compile-small" {
        filter
      } else {
        "[" + Array::make(700, "deep_inventory_record").join(",") + "]"
      }
      {
        input_size: source.length(),
        input_unit: "expression UTF-16 units",
        iterations: if name == "compile-small" {
          1000
        } else {
          20
        },
        expected: source.length(),
        run: () => @jmes.compile(source).source().length(),
      }
    }
    "compiled-filter" => {
      let query = @jmes.compile(filter)
      let data = @json.parse(
        "{\"items\":[{\"price\":8,\"name\":\"A\"},{\"price\":12,\"name\":\"B\"},{\"price\":10,\"name\":\"C\"}]}",
      )
      assert_eq(query.search(data), @json.parse("[\"B\",\"C\"]"))
      {
        input_size: 3,
        input_unit: "records",
        iterations: 1000,
        expected: 2,
        run: () => array_count(query.search(data)),
      }
    }
    "map-zero-budget" | "map-reference-error" => {
      let data = Json::array(Array::make(60000, Json::number(1.0)))
      let source = if name == "map-zero-budget" {
        "map(&@,@)"
      } else {
        "map(&length(@),@)"
      }
      let limits = if name == "map-zero-budget" {
        { ..@jmes.default_limits(), max_results: 0, }
      } else {
        @jmes.default_limits()
      }
      let expected_code = if name == "map-zero-budget" {
        "limit_exceeded"
      } else {
        "invalid_type"
      }
      let query = @jmes.compile(source, limits~)
      {
        input_size: 60000,
        input_unit: "array elements rejected at the first result",
        iterations: 16,
        expected: 1,
        run: () => {
          let code = try {
            query.search(data) |> ignore
            ""
          } catch {
            @jmes.JmesPathError(d) => d.code
          }
          assert_eq(code, expected_code)
          1
        },
      }
    }
    "map-flat" => {
      let size = 60000
      let data = Json::array(
        Array::makei(size, i => Json::number(i.to_double())),
      )
      let query = @jmes.compile("map(&@,@)")
      assert_eq(query.search(data), data)
      {
        input_size: size,
        input_unit: "array elements",
        iterations: 4,
        expected: size,
        run: () => array_count(query.search(data)),
      }
    }
    "map-nested" | "projection-nested" => {
      let groups = 128
      let width = 256
      let data = Json::array(
        Array::makei(groups, group => {
          Json::array(
            Array::makei(width, index => {
              if index % 4 == 0 {
                Json::object(Map([]))
              } else {
                Json::object(
                  Map([
                    ("value", Json::number((group * width + index).to_double())),
                  ]),
                )
              }
            }),
          )
        }),
      )
      let expected = Json::array(
        Array::makei(groups, group => {
          let values : Array[Json] = []
          for index in 0..<width {
            if index % 4 != 0 {
              values.push(Json::number((group * width + index).to_double()))
            } else if name == "map-nested" {
              values.push(Json::null())
            }
          }
          Json::array(values)
        }),
      )
      let source = if name == "map-nested" {
        "map(&map(&value,@),@)"
      } else {
        "[*][*].value"
      }
      let query = @jmes.compile(source)
      assert_eq(query.search(data), expected)
      {
        input_size: groups * width,
        input_unit: "records across 128 arrays",
        iterations: 4,
        expected: groups,
        run: () => array_count(query.search(data)),
      }
    }
    "equality-array" | "equality-first-mismatch" | "equality-last-mismatch" => {
      let size = 100000
      let left = Array::makei(size, i => Json::number((i % 97).to_double()))
      let right = left.copy()
      let matches = name == "equality-array"
      if name == "equality-first-mismatch" {
        right[0] = Json::number(-1.0)
      } else if name == "equality-last-mismatch" {
        right[size - 1] = Json::number(-1.0)
      }
      let data = Json::object(
        Map([("a", Json::array(left)), ("b", Json::array(right))]),
      )
      let query = @jmes.compile("a == b")
      assert_eq(query.search(data), Json::boolean(matches))
      {
        input_size: size,
        input_unit: "elements per compared array",
        iterations: 4,
        expected: if matches {
          1
        } else {
          0
        },
        run: () => {
          match query.search(data) {
            True => 1
            False => 0
            _ => fail("expected comparison boolean")
          }
        },
      }
    }
    "equality-object" => {
      let size = 20000
      let left : Map[String, Json] = Map([])
      let right : Map[String, Json] = Map([])
      for i in 0..<size {
        left["月😀" + i.to_string()] = Json::number(i.to_double())
      }
      for i = size - 1; i >= 0; i = i - 1 {
        right["月😀" + i.to_string()] = Json::number(i.to_double())
      }
      let data = Json::object(
        Map([("a", Json::object(left)), ("b", Json::object(right))]),
      )
      let query = @jmes.compile("a == b")
      assert_eq(query.search(data), Json::boolean(true))
      {
        input_size: size,
        input_unit: "members per compared object",
        iterations: 4,
        expected: 1,
        run: () => {
          match query.search(data) {
            True => 1
            False => 0
            _ => fail("expected comparison boolean")
          }
        },
      }
    }
    "equality-nested" => {
      let groups = 128
      let width = 256
      let left = Json::array(
        Array::makei(groups, group => {
          Json::array(
            Array::makei(width, i => {
              Json::number((group * width + i).to_double())
            }),
          )
        }),
      )
      let right = Json::array(
        Array::makei(groups, group => {
          Json::array(
            Array::makei(width, i => {
              Json::number((group * width + i).to_double())
            }),
          )
        }),
      )
      let query = @jmes.compile("a == b")
      let data = Json::object(Map([("a", left), ("b", right)]))
      assert_eq(query.search(data), Json::boolean(true))
      {
        input_size: groups * width,
        input_unit: "elements across 128 compared arrays",
        iterations: 4,
        expected: 1,
        run: () => {
          match query.search(data) {
            True => 1
            False => 0
            _ => fail("expected comparison boolean")
          }
        },
      }
    }
    "contains-scalar-missing" | "contains-empty" => {
      let size = if name == "contains-empty" { 0 } else { 100000 }
      let data = Json::object(
        Map([
          (
            "items",
            Json::array(Array::makei(size, i => Json::number(i.to_double()))),
          ),
          ("needle", Json::number(-1.0)),
        ]),
      )
      let query = @jmes.compile("contains(items,needle)")
      assert_eq(query.search(data), Json::boolean(false))
      {
        input_size: size,
        input_unit: "candidate scalars",
        iterations: if size == 0 {
          1000
        } else {
          4
        },
        expected: 0,
        run: () => {
          match query.search(data) {
            False => 0
            _ => fail("expected false membership")
          }
        },
      }
    }
    "contains-array-first" | "contains-array-last" | "contains-array-missing" => {
      let size = 20000
      let items = Array::makei(size, i => {
        Json::array(
          Array::makei(8, j => {
            Json::number(if j == 7 { i.to_double() } else { j.to_double() })
          }),
        )
      })
      let index = if name == "contains-array-first" {
        0
      } else if name == "contains-array-last" {
        size - 1
      } else {
        size
      }
      let needle = Json::array(
        Array::makei(8, j => {
          Json::number(if j == 7 { index.to_double() } else { j.to_double() })
        }),
      )
      let data = Json::object(
        Map([("items", Json::array(items)), ("needle", needle)]),
      )
      let query = @jmes.compile("contains(items,needle)")
      let matches = name != "contains-array-missing"
      assert_eq(query.search(data), Json::boolean(matches))
      {
        input_size: size,
        input_unit: "eight-number candidate arrays",
        iterations: 4,
        expected: if matches {
          1
        } else {
          0
        },
        run: () => {
          match query.search(data) {
            True => 1
            False => 0
            _ => fail("expected membership boolean")
          }
        },
      }
    }
    "contains-deep-missing"
    | "contains-deep-first"
    | "contains-deep-validate" => {
      let size = 1024
      let items = Array::makei(size, i => {
        let mut value = Json::number(
          if name == "contains-deep-first" && i == 0 {
            1.0
          } else {
            0.0
          },
        )
        for _ in 0..<64 {
          value = Json::array([value])
        }
        value
      })
      let mut needle = Json::number(1.0)
      for _ in 0..<64 {
        needle = Json::array([needle])
      }
      let data = Json::object(
        Map([("items", Json::array(items)), ("needle", needle)]),
      )
      let query = @jmes.compile(
        if name == "contains-deep-validate" {
          "length(items)"
        } else {
          "contains(items,needle)"
        },
      )
      let expected = if name == "contains-deep-validate" {
        size
      } else if name == "contains-deep-first" {
        1
      } else {
        0
      }
      assert_eq(
        query.search(data),
        if name == "contains-deep-validate" {
          Json::number(size.to_double())
        } else {
          Json::boolean(name == "contains-deep-first")
        },
      )
      {
        input_size: size,
        input_unit: "64-level candidate arrays",
        iterations: 4,
        expected,
        run: () => {
          match query.search(data) {
            True => 1
            False => 0
            Number(count, ..) => count.to_int()
            _ => fail("unexpected deep workload result")
          }
        },
      }
    }
    "contains-object-last" => {
      let size = 20000
      let items = Array::makei(size, i => {
        Json::object(
          Map([
            ("月😀", Json::number(0.0)),
            ("value", Json::number(i.to_double())),
          ]),
        )
      })
      let needle = Json::object(
        Map([
          ("value", Json::number((size - 1).to_double())),
          ("月😀", Json::number(0.0)),
        ]),
      )
      let data = Json::object(
        Map([("items", Json::array(items)), ("needle", needle)]),
      )
      let query = @jmes.compile("contains(items,needle)")
      assert_eq(query.search(data), Json::boolean(true))
      {
        input_size: size,
        input_unit: "two-member candidate objects",
        iterations: 4,
        expected: 1,
        run: () => {
          match query.search(data) {
            True => 1
            _ => fail("expected true membership")
          }
        },
      }
    }
    "equality-singleton" => {
      let depth = 128
      let mut left = Json::number(1.0)
      let mut right = Json::number(1.0)
      for _ in 0..<depth {
        left = Json::array([left])
        right = Json::array([right])
      }
      let data = Json::object(Map([("a", left), ("b", right)]))
      let query = @jmes.compile("a == b")
      assert_eq(query.search(data), Json::boolean(true))
      {
        input_size: depth,
        input_unit: "single-element array levels",
        iterations: 1000,
        expected: 1,
        run: () => {
          match query.search(data) {
            True => 1
            _ => fail("expected equal singleton arrays")
          }
        },
      }
    }
    "equality-singleton-object" => {
      let depth = 128
      let mut left = Json::number(1.0)
      let mut right = Json::number(1.0)
      for _ in 0..<depth {
        left = Json::object(Map([("月😀", left)]))
        right = Json::object(Map([("月😀", right)]))
      }
      let data = Json::object(Map([("a", left), ("b", right)]))
      let query = @jmes.compile("a == b")
      assert_eq(query.search(data), Json::boolean(true))
      {
        input_size: depth,
        input_unit: "single-member object levels",
        iterations: 1000,
        expected: 1,
        run: () => {
          match query.search(data) {
            True => 1
            _ => fail("expected equal single-member objects")
          }
        },
      }
    }
    "contains-deep-object-missing"
    | "contains-deep-object-first"
    | "contains-deep-object-validate" => {
      let size = 512
      let items = Array::makei(size, i => {
        let mut value = Json::number(
          if name == "contains-deep-object-first" && i == 0 {
            1.0
          } else {
            0.0
          },
        )
        for _ in 0..<64 {
          value = Json::object(Map([("月😀", value)]))
        }
        value
      })
      let mut needle = Json::number(1.0)
      for _ in 0..<64 {
        needle = Json::object(Map([("月😀", needle)]))
      }
      let data = Json::object(
        Map([("items", Json::array(items)), ("needle", needle)]),
      )
      let query = @jmes.compile(
        if name == "contains-deep-object-validate" {
          "length(items)"
        } else {
          "contains(items,needle)"
        },
      )
      let expected = if name == "contains-deep-object-validate" {
        size
      } else if name == "contains-deep-object-first" {
        1
      } else {
        0
      }
      assert_eq(
        query.search(data),
        if name == "contains-deep-object-validate" {
          Json::number(size.to_double())
        } else {
          Json::boolean(name == "contains-deep-object-first")
        },
      )
      {
        input_size: size,
        input_unit: "64-level single-member candidate objects",
        iterations: 4,
        expected,
        run: () => {
          match query.search(data) {
            True => 1
            False => 0
            Number(count, ..) => count.to_int()
            _ => fail("unexpected deep object result")
          }
        },
      }
    }
    "contains-singleton-key-missing" => {
      let size = 20000
      let items = Array::makei(size, i => {
        Json::object(Map([("月😀", Json::number(i.to_double()))]))
      })
      let data = Json::object(
        Map([
          ("items", Json::array(items)),
          ("needle", Json::object(Map([("x", Json::number(0.0))]))),
        ]),
      )
      let query = @jmes.compile("contains(items,needle)")
      assert_eq(query.search(data), Json::boolean(false))
      {
        input_size: size,
        input_unit: "single-member objects with a missing key",
        iterations: 4,
        expected: 0,
        run: () => {
          match query.search(data) {
            False => 0
            _ => fail("expected missing-key membership")
          }
        },
      }
    }
    "equality-empty-objects" | "equality-empty-one" => {
      let size = if name == "equality-empty-one" { 0 } else { 20000 }
      let left = if size == 0 {
        Json::object(Map([]))
      } else {
        Json::array(Array::makei(size, _ => Json::object(Map([]))))
      }
      let right = if size == 0 {
        Json::object(Map([]))
      } else {
        Json::array(Array::makei(size, _ => Json::object(Map([]))))
      }
      let data = Json::object(Map([("a", left), ("b", right)]))
      let query = @jmes.compile("a == b")
      assert_eq(query.search(data), Json::boolean(true))
      {
        input_size: if size == 0 {
          1
        } else {
          size
        },
        input_unit: "empty objects per operand",
        iterations: if size == 0 {
          1000
        } else {
          4
        },
        expected: 1,
        run: () => {
          match query.search(data) {
            True => 1
            _ => fail("expected equal empty objects")
          }
        },
      }
    }
    "equality-object-first-missing" => {
      let size = 20000
      let left : Map[String, Json] = Map([])
      let right : Map[String, Json] = Map([])
      for i in 0..<size {
        left["月😀" + i.to_string()] = Json::number(i.to_double())
      }
      right["absent"] = Json::number(0.0)
      for i in 1..<size {
        right["月😀" + i.to_string()] = Json::number(i.to_double())
      }
      let data = Json::object(
        Map([("a", Json::object(left)), ("b", Json::object(right))]),
      )
      let query = @jmes.compile("a == b")
      assert_eq(query.search(data), Json::boolean(false))
      {
        input_size: size,
        input_unit: "object members with the first left key missing",
        iterations: 4,
        expected: 0,
        run: () => {
          match query.search(data) {
            False => 0
            _ => fail("expected missing object key")
          }
        },
      }
    }
    "join-many-short" | "join-unicode" | "join-large-parts" | "join-empty" => {
      let size = if name == "join-many-short" {
        60000
      } else if name == "join-unicode" {
        20000
      } else if name == "join-large-parts" {
        64
      } else {
        0
      }
      let part = if name == "join-unicode" {
        "月😀"
      } else if name == "join-large-parts" {
        "x".repeat(8192)
      } else {
        "a"
      }
      let separator = if name == "join-unicode" {
        "/\n"
      } else if name == "join-large-parts" {
        ","
      } else {
        "-"
      }
      let data = Json::object(
        Map([
          ("separator", Json::string(separator)),
          ("parts", Json::array(Array::make(size, Json::string(part)))),
        ]),
      )
      let expected = if size == 0 {
        ""
      } else {
        (part + separator).repeat(size - 1) + part
      }
      assert_eq(
        expected.length(),
        if size == 0 {
          0
        } else {
          size * part.length() + (size - 1) * separator.length()
        },
      )
      let query = @jmes.compile("join(separator,parts)")
      assert_eq(query.search(data), Json::string(expected))
      {
        input_size: size,
        input_unit: if name == "join-unicode" {
          "3-unit Unicode strings with a 2-unit separator"
        } else if name == "join-large-parts" {
          "8192-unit ASCII strings"
        } else {
          "1-unit ASCII strings"
        },
        iterations: if size == 0 {
          2000
        } else if name == "join-large-parts" {
          2
        } else {
          4
        },
        expected: expected.length(),
        run: () => string_units(query.search(data)),
      }
    }
    "to-string-object" => {
      let size = 2048
      let records = Json::array(
        Array::makei(size, i => {
          Json::object(
            Map([
              ("id", Json::number(i.to_double())),
              ("name", Json::string("月😀/\n")),
              ("active", Json::boolean(i % 2 == 0)),
            ]),
          )
        }),
      )
      let data = Json::object(
        Map([
          ("items", records),
          (
            "meta",
            Json::object(Map([("count", Json::number(size.to_double()))])),
          ),
        ]),
      )
      let expected = @jmes.stringify_bounded(data)
      assert_eq(@json.parse(expected), data)
      let query = @jmes.compile("to_string(@)")
      assert_eq(query.search(data), Json::string(expected))
      {
        input_size: size,
        input_unit: "three-field records in an object with metadata",
        iterations: 2,
        expected: expected.length(),
        run: () => string_units(query.search(data)),
      }
    }
    "to-string-string" => {
      let text = "月😀".repeat(21845) + "x"
      let data = Json::string(text)
      let query = @jmes.compile("to_string(@)")
      assert_eq(text.length(), 65536)
      assert_eq(query.search(data), data)
      {
        input_size: text.length(),
        input_unit: "string UTF-16 units passed through unchanged",
        iterations: 16,
        expected: text.length(),
        run: () => string_units(query.search(data)),
      }
    }
    "to-number-short"
    | "to-number-cancelled-exponent"
    | "to-number-long-significand"
    | "to-number-split-significand"
    | "to-number-integer-significand" => {
      let text = if name == "to-number-short" {
        "125.5"
      } else if name == "to-number-cancelled-exponent" {
        "0." + "0".repeat(100000) + "1e100001"
      } else if name == "to-number-split-significand" {
        "1".repeat(32768) + "." + "1".repeat(32768) + "e-32767"
      } else if name == "to-number-integer-significand" {
        "1".repeat(65536) + "e-65535"
      } else {
        // The nonzero tail lies below the next rounding midpoint. It must
        // still be scanned; truncating by text length must not alter the value.
        "1.0000000000000002" + "1".repeat(65536)
      }
      let expected_value = if name == "to-number-short" {
        125.5
      } else if name == "to-number-cancelled-exponent" {
        1.0
      } else if name == "to-number-split-significand" ||
        name == "to-number-integer-significand" {
        1.1111111111111112
      } else {
        1.0000000000000002
      }
      let data = Json::object(Map([("value", Json::string(text))]))
      let query = @jmes.compile("to_number(value)")
      assert_eq(query.search(data), Json::number(expected_value))
      {
        input_size: text.length(),
        input_unit: "numeric string UTF-16 units",
        iterations: if name == "to-number-short" {
          2000
        } else {
          2
        },
        expected: 1,
        run: () => {
          assert_eq(query.search(data), Json::number(expected_value))
          1
        },
      }
    }
    "to-number-overflow" => {
      // Previously exponent saturation incorrectly returned finite 1e15.
      let text = "0." + "0".repeat(65520) + "1e6553600000"
      let data = Json::object(Map([("value", Json::string(text))]))
      let query = @jmes.compile("to_number(value)")
      let code = try {
        query.search(data) |> ignore
        ""
      } catch {
        @jmes.JmesPathError(d) => d.code
      }
      assert_eq(code, "invalid_value")
      {
        input_size: text.length(),
        input_unit: "overflowing numeric string UTF-16 units",
        iterations: 4,
        expected: 1,
        run: () => {
          let code = try {
            query.search(data) |> ignore
            ""
          } catch {
            @jmes.JmesPathError(d) => d.code
          }
          assert_eq(code, "invalid_value")
          1
        },
      }
    }
    "sort-large" => {
      let size = 8192
      let query = @jmes.compile("sort(@)")
      let data = Json::array(
        Array::makei(size, i => Json::number((i * 4051 % size).to_double())),
      )
      guard query.search(data) is Array(sorted) else {
        fail("expected sorted array")
      }
      for i in 0..<size {
        assert_eq(sorted[i], Json::number(i.to_double()))
      }
      {
        input_size: size,
        input_unit: "numbers",
        iterations: 4,
        expected: size,
        run: () => array_count(query.search(data)),
      }
    }
    "long-string" => {
      let input = "月😀x".repeat(131072)
      let data = Json::string(input)
      let query = @jmes.compile("length(@)")
      {
        input_size: input.length(),
        input_unit: "string UTF-16 units",
        iterations: 4,
        expected: 393216,
        run: () => {
          guard query.search(data) is Number(length, ..) else { panic() }
          length.to_int()
        },
      }
    }
    "validate-wide-array" => {
      let size = 250000
      let data = Json::array(Array::make(size, Json::null()))
      let query = @jmes.compile("length(@)")
      {
        input_size: size,
        input_unit: "array elements",
        iterations: 4,
        expected: size,
        run: () => {
          guard query.search(data) is Number(length, ..) else { panic() }
          length.to_int()
        },
      }
    }
    "validate-wide-object" | "serialize-wide-object" => {
      let size = 60000
      let entries : Map[String, Json] = Map([])
      for i in 0..<size {
        entries["月😀\\/\"" + i.to_string()] = Json::null()
      }
      let data = Json::object(entries)
      let query = @jmes.compile("length(@)")
      assert_eq(query.search(data), Json::number(size.to_double()))
      if name == "validate-wide-object" {
        {
          input_size: size,
          input_unit: "object members",
          iterations: 3,
          expected: size,
          run: () => {
            guard query.search(data) is Number(length, ..) else { panic() }
            length.to_int()
          },
        }
      } else {
        let serialized = @jmes.stringify_bounded(data)
        assert_eq(@json.parse(serialized), data)
        let expected = serialized.length()
        {
          input_size: size,
          input_unit: "object members",
          iterations: 3,
          expected,
          run: () => @jmes.stringify_bounded(data).length(),
        }
      }
    }
    "serialize-large" => {
      let size = 60000
      let text = "moonbit-jmespath-data"
      let data = Json::array(Array::make(size, Json::string(text)))
      {
        input_size: size,
        input_unit: "strings",
        iterations: 3,
        expected: size * (text.length() + 3) + 1,
        run: () => @jmes.stringify_bounded(data).length(),
      }
    }
    "serialize-number-repr" => {
      let size = 60000
      let text = "[" +
        Array::makei(size, i => {
          if i % 2 == 0 {
            (9007199254740992L + i.to_int64()).to_string()
          } else {
            (i - 30000).to_string() + ".00"
          }
        }).join(",") +
        "]"
      let data = @json.parse(text, preserve_number_repr=true)
      assert_eq(@jmes.stringify_bounded(data), text)
      {
        input_size: size,
        input_unit: "numbers with preserved representations",
        iterations: 3,
        expected: text.length(),
        run: () => @jmes.stringify_bounded(data).length(),
      }
    }
    "compile-batch" => {
      let size = 512
      let source = batch_expression(0)
      {
        input_size: size,
        input_unit: "compilations",
        iterations: 4,
        expected: size * source.length(),
        run: () => {
          let mut units = 0
          for _ in 0..<size {
            units += @jmes.compile(source).source().length()
          }
          units
        },
      }
    }
    "batch-repeated" => make_batch(512, false)
    "batch-distinct" => make_batch(512, true)
    "batch-large" => make_batch(8192, false)
    _ => fail("unknown benchmark case: " + name)
  }
}

///|
fn main raise {
  let name = selected_case()
  if name == "" {
    println(Json::array(case_names.map(Json::string)).stringify())
    return
  }
  let bench = make_case(name)
  let operation = bench.run
  assert_eq(operation(), bench.expected)
  let samples : Array[Json] = []
  let mut checksum = 0
  for sample in 0..<12 {
    let start = clock_ms()
    for _ in 0..<bench.iterations {
      checksum += operation()
    }
    if sample >= 3 {
      samples.push(
        Json::number((clock_ms() - start) / bench.iterations.to_double()),
      )
    }
  }
  assert_eq(checksum, 12 * bench.iterations * bench.expected)
  println(
    Json::object(
      Map([
        ("name", Json::string(name)),
        ("inputSize", Json::number(bench.input_size.to_double())),
        ("inputUnit", Json::string(bench.input_unit)),
        ("iterationsPerSample", Json::number(bench.iterations.to_double())),
        ("warmupSamples", Json::number(3.0)),
        ("samplesMsPerOperation", Json::array(samples)),
        ("expectedPerOperation", Json::number(bench.expected.to_double())),
        ("checksum", Json::number(checksum.to_double())),
        ("peakRssKiB", Json::number(peak_rss_kib())),
      ]),
    ).stringify(),
  )
}
