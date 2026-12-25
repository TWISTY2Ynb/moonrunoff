///|
fn main raise {
  let t = @runoff.Triangle::from_json(
    "[[100,110,180,234],[120,180,220],[140,210],[160]]",
  )
  let baseline = @runoff.chain_ladder(t, @runoff.Pattern::fit(t, tail=1.05))
  let recent = @runoff.selected_factors(t, recent=2)
  let windowed = @runoff.chain_ladder(
    t,
    @runoff.Pattern::new(recent.map(fn(s) { s.factor }), tail=1.05),
  )
  assert_true((baseline.total_reserve() - 535.7701149425291).abs() < 1.0e-9)
  assert_true((windowed.total_reserve() - 569.2413793103451).abs() < 1.0e-9)
  let stats = @runoff.selected_factors(t, recent=2, overrides=[(2, 1.1)])
  let p = @runoff.Pattern::new(stats.map(fn(s) { s.factor }), tail=1.05)
  let e = @runoff.chain_ladder(t, p)
  assert_true((e.total_reserve() - 392.6965517241382).abs() < 1.0e-9)
  assert_true(e.reconcile().balanced)
  println(@runoff.diagnostics_json(t, p))
  // Independent historical refits, not a backtest of the full-data overrides.
  println(@runoff.backtest_json(@runoff.rolling_holdout(t)))
  println(@runoff.stress_json(@runoff.factor_sensitivity(t, p)))
}
