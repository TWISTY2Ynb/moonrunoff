///|
test "stress reports retain changes smaller than the total reserve ulp" {
  let p = Pattern::new([2.0, 2.0])
  let t = Triangle::new([[1.0, 1.0, 1.0], [1.0e16, 1.0e16], [1.0]])
  let rows = factor_sensitivity(t, p, shock=0.25)
  assert_eq(rows[0].change, 1.0)
  assert_eq(rows[0].relative_change, Some(1.0 / rows[0].base_reserve))
  let other = stress_pattern(p, [1.25, 1.0])
  assert_eq(compare_stress(t, p, other).change, 1.0)
  assert_eq(compare_stress(t, other, p).change, -1.0)
  assert_true(@json.valid(stress_json(rows)[:]))
  let u = Triangle::new([[1.0, 1.0, 1.0], [1.0e10, 1.0e10], [0.00001]])
  close(factor_sensitivity(u, p)[0].change / 4.0e-7, 1.0)
}

///|
test "fitted growth survives rounding to one and pattern serialization" {
  let b = 9007199254740991.0
  let t = Triangle::new([[1.0, 2.0, 2.0], [b, b], [b]])
  let p = Pattern::fit(t)
  for q in [p, Pattern::from_json(p.to_json()), stress_pattern(p, [1.0, 1.0])] {
    let e = chain_ladder(t, q)
    assert_eq(e.total_reserve(), b / (b + 1.0))
    assert_eq(e.payments()[0].amount, e.total_reserve())
    assert_true(e.reconcile().balanced)
  }
  let u = Triangle::new([[1.0e16, 10000000000000002.0], [1.0e16]])
  for a in [Volume, Simple, Regression] {
    close(chain_ladder(u, Pattern::fit(u, average=a)).total_reserve(), 2.0)
  }
}

///|
test "holdout bias compensates cancellation in either order" {
  let b = 9007199254740992.0
  let t = Triangle::new([
    [1.0, 2.0, 18014398509481988.0, 18014398509481988.0],
    [1.0, 1.0, 2.0],
    [0.0, b],
    [1.0],
  ])
  let rows = rolling_holdout(t)
  for cells in [rows, [rows[2], rows[1], rows[0]], [rows[1], rows[0], rows[2]]] {
    assert_eq(backtest_score(cells).bias, 1.0 / 3.0)
  }
}

///|
test "Cape Cod keeps partial exposure weights below the subnormal boundary" {
  let t = Triangle::new([[0.0, 5.293955920339377e-23], [0.0]])
  let p = Pattern::new([2.0], tail=1.888946593147858e22)
  for x in [9.332636185032189e-302, 1.8665272370064378e-301, 1.0] {
    let result = cape_cod(t, p, [x, x])
    close(result.estimate().total_reserve(), 4.0 / 3.0)
    close(result.rate() * x, 2.0 / 3.0)
  }
}

///|
test "a small single-age shock is measured before adding one" {
  let t = Triangle::new([[1.0, 2.0], [1.0]])
  for f in [1.0, 1.0000000000000002, 1.00000001] {
    for shock in [1.0e-12, 1.0e-15, 0.01] {
      let row = factor_sensitivity(t, Pattern::new([f]), shock~)[0]
      assert_eq(row.change, f * shock)
      assert_eq(row.stressed_reserve, f - 1.0 + row.change)
    }
  }
}

///|
test "regression avoids rounding products before the column normalization" {
  let t = Triangle::new([
    [1.0e-170, 2.0e-150, 2.0e-150],
    [1.0e-144, 1.0e-144],
    [1.0e24],
  ])
  close(
    chain_ladder(t, Pattern::fit(t, average=Regression)).total_reserve() /
    2.0e-8,
    1.0,
  )
  let u = Triangle::new([
    [1.0e-200, 1.0e200, 1.0e200],
    [1.0e140, 1.0e140],
    [1.0e280],
  ])
  close(
    chain_ladder(u, Pattern::fit(u, average=Regression)).total_reserve(),
    1.0,
  )
}

///|
test "pattern precision metadata must agree with its visible factors" {
  for
    bad in [
      "{\"factors\":[1],\"tail\":1,\"factor_excess\":[0.5]}", "{\"factors\":[1],\"tail\":1,\"factor_excess\":[]}",
      "{\"factors\":[1],\"tail\":1,\"factor_excess\":[-1e-17]}", "{\"factors\":[1],\"tail\":1,\"extra\":[0]}",
    ] {
    assert_true(
      try {
        let _ = Pattern::from_json(bad)
        false
      } catch {
        _ => true
      },
    )
  }
}

///|
test "precision reaches prior models, overrides and the audited request path" {
  let b = 9007199254740991.0
  let t = Triangle::new([[1.0, 2.0, 2.0], [b, b], [b]])
  let p = Pattern::fit(t)
  let prior = [0.0, 0.0, b]
  for e in [bornhuetter_ferguson(t, p, prior), benktander(t, p, prior)] {
    close(e.total_reserve(), 1.0)
    close(e.payments()[0].amount, 1.0)
  }
  let input = "{\"triangle\":[[1,2,2],[9007199254740991,9007199254740991],[9007199254740991]],\"audit\":true"
  let result = execute_request(input + "}")
  assert_true(result.contains("\"factor_excess\":"))
  assert_true(result.contains("\"total_reserve\":0.9999999999999999"))
  for
    suffix in [
      ",\"recent\":1}", ",\"excluded\":[[0,0]]}", ",\"overrides\":[[0,1]]}",
    ] {
    assert_true(execute_request(input + suffix).contains("\"payments\":[]"))
  }
}
