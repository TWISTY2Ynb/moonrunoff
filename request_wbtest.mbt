///|
test "request engine routes models and rejects silent configuration mistakes" {
  let input = "{\"triangle\":[[100,150,180],[120,180],[140]]}"
  assert_true(execute_request(input).contains("total_reserve"))
  for
    suffix in [
      ",\"unknown\":1", ",\"iterations\":2", ",\"exposure\":[1,2,3]", ",\"action\":\"backtest\",\"factors\":[1.5,1.2]",
    ] {
    let bad = "{\"triangle\":[[100,150,180],[120,180],[140]]" + suffix + "}"
    assert_true(
      try {
        let _ = execute_request(bad)
        false
      } catch {
        _ => true
      },
    )
  }
  assert_true(@json.valid(execute_request_result("invalid")[:]))
}

///|
test "integer controls reject fractions rounded to integers by Double" {
  let base = "{\"triangle\":[[1,2,3],[1,2],[1]],"
  for
    field in [
      "\"recent\":1.00000000000000001", "\"recent\":1e-400", "\"recent\":-1e-9999999999",
      "\"recent\":99999999999999999999e-20", "\"excluded\":[[1e-400,0]]", "\"excluded\":[[0,1e-400]]",
      "\"overrides\":[[1e-400,1.5]]", "\"estimator\":\"benktander\",\"prior\":[2,2,2],\"iterations\":1.00000000000000001",
    ] {
    let report = execute_request_result(base + field + "}")
    assert_true(report.contains("moonrunoff/error/v1"))
    assert_true(report.contains("fractional"))
  }
}

///|
test "decimal and exponential integer controls retain their exact meaning" {
  let base = "{\"triangle\":[[1,2,3],[1,3],[1]],\"recent\":"
  for token in ["1.0", "10e-1", "0.00100E+3", "1000.0e-3"] {
    assert_eq(execute_request(base + token + "}"), execute_request(base + "1}"))
  }
  for token in ["-0", "0.00e-400", "0e+100"] {
    assert_eq(execute_request(base + token + "}"), execute_request(base + "0}"))
  }
}
