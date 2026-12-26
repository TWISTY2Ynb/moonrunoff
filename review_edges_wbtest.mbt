///|
test "diagnostics retain a modeled change smaller than the displayed balance ulp" {
  let b = 18014398509481984.0
  let t = Triangle::new([[1.0, 2.0, 2.0], [b, b], [b]])
  let p = Pattern::fit(t)
  let pairs = pair_diagnostics(t, p)
  assert_eq(pairs[1].expected, b)
  assert_eq(pairs[1].residual, -1.0)
  assert_eq(pairs[0].residual, 1.0)
  let s = fit_summary(t, p)
  assert_eq(s.mean_absolute_residual, 2.0 / 3.0)
  close(s.root_mean_square_residual, (2.0 / 3.0).sqrt())
  let result = execute_request(
    "{\"action\":\"diagnostics\",\"triangle\":[[1,2,2],[18014398509481984,18014398509481984],[18014398509481984]],\"audit\":true}",
  )
  assert_true(
    result.contains("\"fit\":{\"count\":3,\"mae\":0.6666666666666666"),
  )
}

///|
test "stress serialization rejects contradictory directions and implausible gaps" {
  let b = 1.0e12
  for
    (start, end, amount) in [
      (b, b + 0.01, -0.01),
      (1.0, 2.0000000000000004, 1.0),
      (b + 0.01, b, 0.01),
      (b, b + 0.01, 0.0),
      (b, b + 0.01, 0.04),
      (b, b, 0.01),
      (b, b + 0.0001220703125, -0.00001),
    ] {
    let row : StressResult = {
      name: "contradiction",
      base_reserve: start,
      stressed_reserve: end,
      change: amount,
      relative_change: Some(amount / start),
    }
    assert_true(
      try {
        ignore(stress_json([row]))
        false
      } catch {
        Value(_) => true
        _ => false
      },
    )
  }
  for
    (start, end, amount) in [
      (b, b + 0.01, 0.01),
      (b + 0.01, b, -0.01),
      (b, b, 0.00001),
      (b, b, -0.00001),
    ] {
    let row : StressResult = {
      name: "rounded",
      base_reserve: start,
      stressed_reserve: end,
      change: amount,
      relative_change: Some(amount / start),
    }
    assert_true(@json.valid(stress_json([row])[:]))
  }
}

///|
test "increment round trips handle opposite ties before and after powers of two" {
  for
    row in [
      [0.12, 1.9999999999999998, 2.0],
      [1.5, 9007199254740991.0, 9007199254740992.0],
      [0.5, 9007199254740991.0, 9007199254740992.0],
      [0.12, 1.9999999999999998, 1.9999999999999998],
      [0.12, 2.0, 2.0],
      [1.0, 9007199254740994.0, 9007199254740996.0],
    ] {
    let t = Triangle::new([row, [1.0, 2.0], [1.0]])
    let data = t.incremental()
    assert_eq(Triangle::from_incremental(data).cumulative(), t.cumulative())
    assert_eq(
      Triangle::from_csv(t.to_csv(incremental=true), incremental=true).cumulative(),
      t.cumulative(),
    )
    assert_eq(
      Triangle::from_json(t.to_json(incremental=true), incremental=true).cumulative(),
      t.cumulative(),
    )
  }
}

///|
test "diagnostic discrepancies survive multiplication rounding on either side of factor two" {
  let x = 9007199254740991.0
  for
    (factor, observed, residual) in [
      (3.0, 27021597764222972.0, -1.0),
      (1.75, 15762598695796734.0, -0.25),
    ] {
    let t = Triangle::new([[x, observed], [1.0]])
    let pair = pair_diagnostics(t, Pattern::new([factor]))[0]
    assert_eq(pair.expected, observed)
    assert_eq(pair.residual, residual)
  }
}

///|
test "holdout prediction rounds only once before scoring" {
  for
    (first, second, base, next) in [
      (4.0, 7.0, 9007199254740989.0, 15762598695796730.0),
      (5.0, 9.0, 7.0, 12.6),
    ] {
    let t = Triangle::new([[first, second, second], [base, next], [1.0]])
    for average in [Volume, Simple, Regression] {
      let pair = holdout(t, 1, average~)[0]
      assert_eq(pair.predicted, next)
      assert_eq(pair.error, 0.0)
      assert_eq(rolling_holdout(t, average~)[0].predicted, next)
    }
  }
}

///|
test "flat development after final payment preserves the exact terminal balance" {
  for base in [0.7, 12610078956637388.0] {
    let t = Triangle::new([
      [0.0, 0.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 0.0],
      [0.0, 0.0],
      [base],
    ])
    for
      factors in [
        [1.125, 1.125, 1.375, 1.0],
        [1.125, 1.375, 1.0, 1.0],
        [1.125, 1.0, 1.375, 1.0],
      ] {
      let p = Pattern::new(factors)
      let e = chain_ladder(t, p)
      let row = e.projected_cumulative(t)[4]
      for pay in e.payments() {
        if pay.origin == 4 && pay.amount == 0.0 {
          assert_eq(row[pay.age], row[pay.age - 1])
        }
      }
      assert_eq(row[3], e.origins[4].ultimate)
    }
  }
}

///|
test "exact binary shocks preserve development, tail and compensating gains across two" {
  let b = 9007199254740992.0
  let t = Triangle::new([[0.0, 0.0], [b]])
  let m = 6004799503160662.0 / b
  for (f, tail, up, tail_up) in [(1.5, 1.0, 2.0, 1.0), (1.0, 1.5, 1.0, 2.0)] {
    let p = stress_pattern(
      Pattern::new([f], tail~),
      [if f > 1.0 { m } else { 1.0 }],
      tail_multiplier=if tail > 1.0 { m } else { 1.0 },
    )
    let q = stress_pattern(p, [up], tail_multiplier=tail_up)
    for mid in [q, Pattern::from_json(q.to_json())] {
      let r = stress_pattern(mid, [1.0 / up], tail_multiplier=1.0 / tail_up)
      assert_eq(chain_ladder(t, r).total_reserve(), 1.0)
      assert_eq(compare_stress(t, p, r).change, 0.0)
    }
  }
  let u = Triangle::new([[0.0, 0.0, 0.0], [0.0, 0.0], [b]])
  let p = stress_pattern(Pattern::new([1.5, 2.0]), [m, 1.0])
  assert_eq(compare_stress(u, p, stress_pattern(p, [2.0, 0.5])).change, 0.0)
  let fitted = Pattern::fit(Triangle::new([[1.0, 2.0, 2.0], [b, b], [b]]))
  let restored = stress_pattern(stress_pattern(fitted, [2.0, 1.0]), [0.5, 1.0])
  assert_eq(chain_ladder(u, restored).total_reserve(), 1.0)
}

///|
test "fitting also retains representable growth when the displayed factor is two" {
  let x = 2251799813685248.0
  let t = Triangle::new([[x, 2.0 * x, 2.0 * x], [x, 2.0 * x + 1.0], [2.0 * x]])
  for average in [Volume, Simple, Regression] {
    let p = Pattern::fit(t, average~)
    assert_eq(p.factors()[0], 2.0)
    assert_eq(p.growth[0], 1.0000000000000002)
    assert_eq(chain_ladder(t, p).total_reserve(), 4503599627370497.0)
    let restored = stress_pattern(Pattern::from_json(p.to_json()), [0.5, 1.0])
    assert_eq(chain_ladder(t, restored).total_reserve(), 0.5)
  }
}
