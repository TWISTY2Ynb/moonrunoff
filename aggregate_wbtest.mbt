///|
fn flat_claims(values : Array[Double]) -> Triangle raise RunoffError {
  Triangle::new(
    Array::makei(values.length(), fn(i) {
      Array::make(values.length() - i, values[i])
    }),
  )
}

///|
test "portfolio totals retain every unit in any order across models and views" {
  let big = 9007199254740992.0
  let expected = 9007199254740994.0
  let p = Pattern::new([1.0, 1.0], tail=2.0)
  for values in [[big, 1.0, 1.0], [1.0, big, 1.0], [1.0, 1.0, big]] {
    let t = flat_claims(values)
    let twice = values.map(fn(v) { 2.0 * v })
    for
      e in [
        chain_ladder(t, p),
        bornhuetter_ferguson(t, p, twice),
        benktander(t, p, twice),
        cape_cod(t, p, twice).estimate(),
      ] {
      assert_eq(e.total_latest(), expected)
      assert_eq(e.total_reserve(), expected)
      assert_eq(e.total_ultimate(), 2.0 * expected)
      let r = e.reconcile(relative_tolerance=0.0)
      assert_eq(r.payment_total, expected)
      assert_eq(r.calendar_total, expected)
      assert_true(r.balanced)
    }
    assert_eq(compare_stress(t, p, p).base_reserve, expected)
    assert_eq(factor_sensitivity(t, p, shock=0.0)[0].base_reserve, expected)
    assert_eq(cape_cod(t, p, twice).adjusted_exposure(), expected)
    assert_eq(cape_cod(t, p, [2.0, 2.0, 2.0]).rate(), expected / 3.0)
    assert_eq(t.development_totals()[0], expected)
  }
}

///|
test "reported and calendar totals retain many individually sub-ulp payments" {
  let values = Array::make(65, 100.0)
  values[0] = 1152921504606846976.0
  let t = flat_claims(values)
  let p = Pattern::new(Array::make(64, 1.0), tail=2.0)
  let e = chain_ladder(t, p)
  assert_eq(e.total_reserve(), 1152921504606853376.0)
  assert_eq(
    e.reconcile(relative_tolerance=0.0).payment_total,
    1152921504606853376.0,
  )
  let b = 9007199254740992.0
  let x = Triangle::new([[0.0, 0.0, b], [0.0, 1.0], [1.0]])
  assert_eq(x.calendar_totals()[2], 9007199254740994.0)
  let y = flat_claims([0.0, b, 1.0, 1.0])
  let c = chain_ladder(y, Pattern::new([2.0, 2.0, 2.0]))
  assert_eq(c.calendar_payments()[4], 9007199254740994.0)
}

///|
test "aggregate overflow is detected on both sides of the last rounding midpoint" {
  let top = 1.7976931348623157e308
  let q = 4.9896007738368e291
  let p = Pattern::new([1.0, 1.0, 1.0])
  assert_eq(
    chain_ladder(flat_claims([top, q, 0.0, 0.0]), p).total_latest(),
    top,
  )
  for values in [[top, q, q, 0.0], [top, q, q, q], [q, q, q, top]] {
    let unpaid = bornhuetter_ferguson(
      flat_claims([0.0, 0.0, 0.0, 0.0]),
      Pattern::new([1.0, 1.0, 1.0], tail=1.0e20),
      values,
    )
    assert_true(
      try {
        ignore(unpaid.total_reserve())
        false
      } catch {
        Numerical(_) => true
        _ => false
      },
    )
    let e = chain_ladder(flat_claims(values), p)
    assert_true(
      try {
        ignore(e.total_latest())
        false
      } catch {
        Numerical(_) => true
        _ => false
      },
    )
    assert_true(
      try {
        ignore(e.total_ultimate())
        false
      } catch {
        Numerical(_) => true
        _ => false
      },
    )
    assert_true(
      try {
        ignore(e.reconcile())
        false
      } catch {
        Numerical(_) => true
        _ => false
      },
    )
    assert_true(
      try {
        ignore(e.to_json())
        false
      } catch {
        Numerical(_) => true
        _ => false
      },
    )
  }
}

///|
test "factor statistics and scoring keep small contributions after large ones" {
  let b = 9007199254740992.0
  let expected = 9007199254740994.0
  let t = flat_claims([b, 1.0, 1.0, 1.0])
  let stat = development_factors(t)[0]
  assert_eq(stat.denominator, expected)
  assert_eq(stat.numerator, expected)
  let cells : Array[HoldoutCell] = Array::makei(3, fn(i) {
    let v = if i == 0 { b } else { 1.0 }
    {
      cutoff: i + 1,
      origin: 1,
      age: i + 1,
      predicted: v,
      observed: 0.0,
      error: v,
    }
  })
  let score = backtest_score(cells)
  assert_eq(score.mean_absolute_error, expected / 3.0)
  assert_eq(score.bias, score.mean_absolute_error)
  let y = Triangle::new([[0.0, b, b, b], [0.0, 1.0, 1.0], [0.0, 1.0], [0.0]])
  assert_eq(
    fit_summary(y, Pattern::new([1.0, 1.0, 1.0])).mean_absolute_residual,
    expected / 6.0,
  )
}

///|
test "independent sensitivity rounding includes the low bits of the base" {
  let t = flat_claims([9007199254740992.0, 0.0, 1.0])
  let p = Pattern::new([1.0, 1.0], tail=2.0)
  let s = factor_sensitivity(t, p, shock=0.5)[0]
  let exact = compare_stress(t, p, stress_pattern(p, [1.5, 1.0]))
  assert_eq(s.change, 1.0)
  assert_eq(s.stressed_reserve, 9007199254740994.0)
  assert_eq(s.stressed_reserve, exact.stressed_reserve)
}

///|
test "RMS keeps small squared terms independent of holdout order" {
  let cells : Array[HoldoutCell] = Array::makei(65, fn(i) {
    let v = if i == 0 { 134217728.0 } else { 1.0 }
    {
      cutoff: i + 1,
      origin: 1,
      age: i + 1,
      predicted: v,
      observed: 0.0,
      error: v,
    }
  })
  let forward = backtest_score(cells)
  let reversed = Array::makei(65, fn(i) { cells[64 - i] })
  let reverse = backtest_score(reversed)
  assert_eq(forward.root_mean_square_error, reverse.root_mean_square_error)
  assert_eq(forward.root_mean_square_error, (18014398509482048.0 / 65.0).sqrt())
}

///|
test "Cape Cod checks the aggregate after restoring the exposure scale" {
  let unit = 1L.reinterpret_as_double()
  let t = Triangle::new([[0.0, 2.0 * unit], [0.0]])
  let result = cape_cod(t, Pattern::new([1.0], tail=2.0), [unit, unit])
  assert_eq(result.adjusted_exposure(), unit)
  assert_eq(result.rate(), 2.0)
  assert_eq(result.estimate().total_reserve(), 2.0 * unit)
  assert_true(
    try {
      ignore(cape_cod(t, Pattern::new([1.0], tail=4.0), [unit, unit]))
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
}

///|
test "incremental prefixes retain residuals, inputs, calendar slices and fitted growth" {
  let b = 40000000000000000.0
  for row in [[b, 5.0, 13.0, 6.0], [b, 10.0, 3.0, 11.0]] {
    let input = [row.copy(), [0.0, 0.0, 0.0], [0.0, 0.0], [b]]
    let t = Triangle::from_incremental(input)
    input[0][1] = 0.0
    let out = t.incremental()
    out[0][2] = 0.0
    assert_eq(t.incremental()[0], row)
    assert_eq(t.at_calendar(2).incremental()[0], [b, row[1], row[2]])
    assert_eq(t.development_totals()[1], row[1])
    assert_eq(t.calendar_totals()[2], row[2])
    assert_eq(t.latest()[0], b + 24.0)
    assert_eq(t.scale(2.0).incremental()[0], row.map(fn(x) { x * 2.0 }))
    assert_eq(t.combine(t).incremental()[0], t.scale(2.0).incremental()[0])
    let fitted = Pattern::fit(t)
    close(chain_ladder(t, fitted).total_reserve(), 24.0)
    assert_eq(
      Triangle::from_csv(t.to_csv(incremental=true), incremental=true).incremental()[0],
      row,
    )
    assert_eq(
      Triangle::from_json(t.to_json(incremental=true), incremental=true).incremental()[0],
      row,
    )
  }
}

///|
test "an exact incremental prefix can overflow despite finite pairwise additions" {
  let q = 2.7442804256102397e292
  assert_true(
    try {
      ignore(
        Triangle::from_incremental([
          [1.7976931348623153e308, q, q],
          [0.0, 0.0],
          [0.0],
        ]),
      )
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
}

///|
test "Cape Cod rounds tiny adjusted exposure once, including a share below one ulp" {
  let u = 1L.reinterpret_as_double()
  let t = Triangle::new([[0.0, 0.0], [1.0e-300]])
  for factor in [9007199254740992.0, 1.0e300] {
    let p = Pattern::new([factor], tail=2.0)
    assert_eq(cape_cod(t, p, [u, u]).adjusted_exposure(), u)
    assert_eq(cape_cod(t, p, [5.0 * u, u]).adjusted_exposure(), 3.0 * u)
  }
}
