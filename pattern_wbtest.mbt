///|
test "CDF includes tail once and defends against caller mutation" {
  let xs = [1.5, 1.2]
  let p = Pattern::new(xs, tail=1.1)
  xs[0] = 9.0
  close(p.cumulative_factors()[0], 1.98)
  close(p.reported_fraction(1), 1.0 / 1.32)
  assert_true(
    try {
      let _ = Pattern::new([0.9])
      false
    } catch {
      _ => true
    },
  )
  assert_true(
    try {
      let _ = Pattern::new([1.0e308, 1.0e308])
      false
    } catch {
      _ => true
    },
  )
}

///|
test "fitted gains accumulate before CDF and reciprocal rounding" {
  let b = 1.0e16
  // The n-2 non-flat factors telescope to (b+n-1)/(b+1).
  for
    (n, cdf, reported) in [
      (3, 1.0, 0.9999999999999999),
      (4, 1.0000000000000002, 0.9999999999999998),
      (128, 1.0000000000000127, 0.9999999999999875),
    ] {
    let t = Triangle::new(
      Array::makei(n, fn(i) {
        Array::makei(n - i, fn(j) {
          if i == 0 {
            (j + 1).min(n - 1).to_double()
          } else if i == 1 || i == n - 1 {
            b
          } else {
            0.0
          }
        })
      }),
    )
    let p = Pattern::fit(t)
    for q in [p, Pattern::from_json(p.to_json())] {
      assert_eq(q.cumulative_factors()[0], cdf)
      assert_eq(q.reported_fraction(0), reported)
      assert_eq(q.reported_fraction(n - 1), 1.0)
      close(chain_ladder(t, q).origins()[n - 1].reserve, (n - 2).to_double())
    }
  }
}

///|
test "CDF retains repeated hidden gains even with a large tail" {
  let p = Pattern::from_json(
    "{\"factors\":[1,1],\"tail\":4,\"factor_excess\":[1e-16,1e-16]}",
  )
  assert_eq(p.cumulative_factors()[0], 4.000000000000001)
  assert_eq(p.reported_fraction(0), 0.24999999999999994)
  let large = Pattern::new([1.0], tail=1.7976931348623157e308)
  assert_eq(large.reported_fraction(0), 1.0 / 1.7976931348623157e308)
}
