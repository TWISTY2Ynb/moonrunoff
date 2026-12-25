///|
test "reject inconsistent external stress and holdout records" {
  let good : StressResult = {
    name: "ok",
    base_reserve: 100.0,
    stressed_reserve: 110.0,
    change: 10.0,
    relative_change: Some(0.1),
  }
  let _ = stress_json([good])
  for
    bad in [
      { ..good, change: -99.0, },
      { ..good, relative_change: None, },
      { ..good, name: "", },
    ] {
    assert_true(
      try {
        let _ = stress_json([bad])
        false
      } catch {
        _ => true
      },
    )
  }
  let cell : HoldoutCell = {
    cutoff: 1,
    origin: 1,
    age: 1,
    observed: 1.0,
    predicted: 2.0,
    error: 1.0,
  }
  for
    bad in [
      [cell, cell],
      [{ ..cell, cutoff: -3, origin: -1, age: -1, }],
      [{ ..cell, age: 2, }],
      [{ ..cell, cutoff: 127, age: 127, }],
    ] {
    assert_true(
      try {
        let _ = backtest_json(bad)
        false
      } catch {
        Shape(_) => true
        _ => false
      },
    )
  }
}

///|
test "raw nonzero numbers cannot silently become zero in JSON CSV or requests" {
  for token in ["1e-400", "-1e-400", "-0.01E-999"] {
    assert_true(
      try {
        let _ = Triangle::from_json("[[\{token},2],[3]]")
        false
      } catch {
        _ => true
      },
    )
    assert_true(
      try {
        let _ = Triangle::from_csv(
          "origin,age,value\n0,0,\{token}\n0,1,2\n1,0,3\n",
        )
        false
      } catch {
        _ => true
      },
    )
    let reply = execute_request_result("{\"triangle\":[[1,2],[\{token}]]}")
    assert_true(reply.contains("moonrunoff/error/v1"))
  }
  assert_eq(Triangle::from_json("[[-0,0.000e-400],[1]]").at(0, 1), 0.0)
}

///|
test "diagnostic scope distinguishes manual and fitted pairs" {
  let base = "{\"triangle\":[[10,100,100],[10,20],[10]],\"action\":\"diagnostics\",\"audit\":true,"
  let report = execute_request(base + "\"excluded\":[[0,0]]}")
  assert_true(report.contains("\"scope\":\"all_observed\""))
  assert_true(report.contains("\"selection_reason\":\"excluded\""))
  assert_true(report.contains("\"used_for_fit\":false"))
  let manual = execute_request(base + "\"factors\":[2,1]}")
  assert_true(manual.contains("\"fit\":null"))
  for
    opt in [
      "\"factors\":[2,1],\"average\":\"simple\"}", "\"factors\":[2,1],\"average\":\"volume\"}",
    ] {
    assert_true(
      execute_request_result(base + opt).contains("moonrunoff/error/v1"),
    )
  }
}
