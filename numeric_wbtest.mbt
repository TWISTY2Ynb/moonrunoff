///|
test "small modeled reserves survive a large latest balance" {
  let t = Triangle::new([[1.0, 2.0], [1.0e16]])
  let p = Pattern::fit(t)
  let prior = [0.0, 2.0]
  for
    e in [
      bornhuetter_ferguson(t, p, prior),
      benktander(t, p, prior, iterations=1),
    ] {
    assert_eq(e.total_reserve(), 1.0)
    assert_eq(e.payments()[0].amount, 1.0)
    assert_true(e.reconcile().balanced)
  }
  let f = 1.0000000000000002
  assert_eq(
    chain_ladder(t, Pattern::new([f])).total_reserve(),
    1.0e16 * (f - 1.0),
  )
}

///|
test "near-unit first factor and tiny tail retain independent weights" {
  let t = Triangle::new([[1.0, 1.0, 1.0], [1.0, 1.0], [1.0]])
  let f = 1.0000000000000002
  let e = chain_ladder(t, Pattern::new([f, 1.1], tail=f))
  let p = e.payments().filter(fn(row) { row.origin == 2 })
  assert_eq(p.length(), 3)
  close(p[0].amount / (f - 1.0), 1.0)
  close(p[2].amount / (f - 1.0), f * 1.1)
  assert_eq(e.projected_cumulative(t)[2][1], f)
  assert_true(e.reconcile().balanced)
}

///|
test "regression is stable before squaring across scales and selection" {
  for x in [1.0e-200, 1.0e-162, 1.0, 1.0e200] {
    let t = Triangle::new([[2.0 * x, 3.0 * x], [100.0]])
    let p = Pattern::fit(t, average=Regression)
    close(p.factors()[0], 1.5)
    close(chain_ladder(t, p).total_reserve(), 50.0)
  }
  let t = Triangle::new([
    [1.0e200, 1.0e200, 1.0e200],
    [2.0e-162, 3.0e-162],
    [1.0],
  ])
  close(selected_factors(t, average=Regression, recent=1)[0].factor, 1.5)
  close(
    selected_factors(t, average=Regression, excluded=[(0, 0)])[0].factor,
    1.5,
  )
}

///|
test "scaled residuals and holdouts do not square the raw amount" {
  for x in [1.0e-200, 1.0, 1.0e200] {
    let t = Triangle::new([[x, 2.0 * x], [1.0]])
    let fit = fit_summary(t, Pattern::new([1.0]))
    assert_eq(fit.root_mean_square_residual, x)
    let u = Triangle::new([[1.0, 2.0, 2.0], [x, 3.0 * x], [1.0]])
    let score = backtest_score(rolling_holdout(u))
    assert_eq(score.root_mean_square_error, score.mean_absolute_error)
    close(score.root_mean_square_error / x, 1.0)
    let many = fit_summary(
      Triangle::new([[x, 2.0 * x, 2.0 * x], [x, 4.0 * x], [x]]),
      Pattern::new([1.0, 1.0]),
    )
    close(many.root_mean_square_residual / x, (10.0 / 3.0).sqrt())
    assert_true(many.root_mean_square_residual >= many.mean_absolute_residual)
  }
}

///|
test "Cape Cod rejects unrepresentable rates but accepts true zero and valid units" {
  let t = Triangle::new([[1.0e-200, 2.0e-200], [1.0e-200]])
  let p = Pattern::new([2.0])
  for unit in [1.0, 1.0e80, 1.0e-100] {
    close(
      cape_cod(t, p, [unit, unit]).estimate().total_reserve() / 1.0e-200,
      1.0,
    )
  }
  assert_true(
    try {
      let _ = cape_cod(t, p, [1.0e200, 1.0e200])
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
  assert_eq(cape_cod(t.scale(0.0), p, [1.0e200, 1.0e200]).rate(), 0.0)
}

///|
test "positive amounts and shocks cannot disappear into zero" {
  let tiny = Triangle::new([[1.0, 2.0], [1.0e-310]])
  let p = Pattern::new([1.0000000000000002])
  assert_true(
    try {
      let _ = chain_ladder(tiny, p)
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      let _ = bornhuetter_ferguson(tiny, p, [0.0, 1.0e-310])
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      let _ = Triangle::from_incremental([[1.0e16, 1.0], [1.0e16]])
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      let _ = factor_sensitivity(tiny, p, shock=1.0e-20)
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      let _ = tiny.scale(1.0e-20)
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      let _ = tiny.restate([1.0, 1.0e-20])
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
  let e = chain_ladder(tiny, Pattern::new([2.0]))
  assert_true(
    try {
      let _ = e.discounted_reserves([1.0e20, 0.0])
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
  assert_eq(
    factor_sensitivity(tiny, Pattern::new([2.0]), shock=0.0)[0].change,
    0.0,
  )
  assert_eq(tiny.scale(0.0).latest()[1], 0.0)
}
