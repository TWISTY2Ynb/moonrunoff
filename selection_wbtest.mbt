///|
test "selection changes observed window and overrides sparse periods" {
  let t = Triangle::new([[100.0, 150.0, 180.0], [200.0, 400.0], [50.0]])
  close(selected_factors(t, recent=1)[0].factor, 2.0)
  close(selected_factors(t, excluded=[(1, 0)])[0].factor, 1.5)
  close(selected_factors(t, overrides=[(1, 1.1)])[1].factor, 1.1)
  assert_true(
    try {
      let _ = selected_factors(t, excluded=[(2, 0)])
      false
    } catch {
      _ => true
    },
  )
  assert_true(
    try {
      let _ = selected_factors(t, overrides=[(0, 1.1), (0, 1.2)])
      false
    } catch {
      _ => true
    },
  )
}

///|
test "window fitting keeps growth that explicit display factors cannot encode" {
  let b = 1.0e16
  let t = Triangle::new([[1.0, 2.0, 2.0], [b, b], [b]])
  let p = Pattern::fit(t, recent=2, overrides=[(1, 1.0)])
  assert_eq(selected_factors(t, recent=2)[0].factor, 1.0)
  for q in [p, Pattern::from_json(p.to_json())] {
    let e = chain_ladder(t, q)
    close(e.total_reserve(), 1.0)
    close(e.payments()[0].amount, 1.0)
    assert_true(e.reconcile().balanced)
    assert_eq(
      cape_cod(t, q, [1.0e-20, 1.0e-20, 1.0]).adjusted_exposure(),
      0.9999999999999999,
    )
  }
  for
    flat in [
      Pattern::new([1.0, 1.0]),
      Pattern::fit(t, recent=1),
      Pattern::fit(t, excluded=[(0, 0)]),
      Pattern::fit(t, overrides=[(0, 1.0)]),
    ] {
    assert_eq(chain_ladder(t, flat).total_reserve(), 0.0)
  }
}

///|
test "combined selection controls use the same pattern in the library and request engine" {
  let t = Triangle::new([
    [1.0, 4.0, 4.0, 4.0],
    [2.0, 6.0, 6.0],
    [3.0, 6.0],
    [4.0],
  ])
  let p = Pattern::fit(
    t,
    average=Simple,
    recent=2,
    excluded=[(1, 0)],
    overrides=[(2, 1.5)],
    tail=2.0,
  )
  assert_eq(p.cumulative_factors(), [6.0, 3.0, 3.0, 2.0])
  let e = chain_ladder(t, p)
  assert_eq(e.total_reserve(), 48.0)
  let request =
    #|{"triangle":[[1,4,4,4],[2,6,6],[3,6],[4]],"average":"simple","recent":2,"excluded":[[1,0]],"overrides":[[2,1.5]],"tail":2}
  assert_eq(execute_request(request), e.to_json())
  assert_true(
    try {
      ignore(Pattern::fit(t, recent=5))
      false
    } catch {
      Selection(_) => true
      _ => false
    },
  )
}
