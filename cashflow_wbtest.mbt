///|
test "future cashflow reconciles both BF and chain-ladder with separate tail" {
  let t = Triangle::new([[100.0, 150.0, 180.0], [120.0, 180.0], [140.0]])
  let p = Pattern::new([1.5, 1.2], tail=1.1)
  for
    e in [chain_ladder(t, p), bornhuetter_ferguson(t, p, [200.0, 230.0, 260.0])] {
    let mut sum = 0.0
    let by_origin = Array::make(3, 0.0)
    for payment in e.payments() {
      assert_true(payment.calendar >= 3)
      assert_true(payment.amount >= 0.0)
      by_origin[payment.origin] += payment.amount
      sum += payment.amount
    }
    close(sum, e.total_reserve())
    for i in 0..<3 {
      close(by_origin[i], e.origins()[i].reserve)
    }
  }
}

///|
test "decimal weights with trailing unit factor complete all reports" {
  let t = Triangle::new([
    [1.0, 1.001, 1.1011, 1.1011],
    [1.0, 1.001, 1.1011],
    [1.0, 1.001],
    [1.0],
  ])
  let p = Pattern::new([1.001, 1.1, 1.0])
  for
    e in [
      chain_ladder(t, p),
      chain_ladder(t, Pattern::fit(t)),
      bornhuetter_ferguson(t, p, [2.0, 2.0, 2.0, 2.0]),
      benktander(t, p, [2.0, 2.0, 2.0, 2.0]),
      cape_cod(t, p, [2.0, 2.0, 2.0, 2.0]).estimate(),
    ] {
    let payments = e.payments()
    for payment in payments {
      assert_true(payment.amount >= 0.0)
      if payment.age == 3 {
        assert_eq(payment.amount, 0.0)
      }
    }
    assert_true(e.reconcile().balanced)
    assert_true(@json.valid(e.to_json()[:]))
    let discounted = e.discounted_reserves([0.0, 0.0, 0.0, 0.0])
    let projected = e.projected_cumulative(t)
    for i in 0..<4 {
      close(discounted[i], e.origins()[i].reserve)
      close(projected[i][3], e.origins()[i].ultimate)
    }
  }
  assert_true(
    @json.valid(
      execute_request(
        "{\"triangle\":[[1,1.001,1.1011,1.1011],[1,1.001,1.1011],[1,1.001],[1]]}",
      )[:],
    ),
  )
}

///|
test "cashflow remaining budget across scales flat periods and tail" {
  for scale in [1.0e-200, 1.0e-12, 1.0, 1.0e12, 1.0e200] {
    let t = Triangle::new([
      [scale, scale * 1.001, scale * 1.1011, scale * 1.1011],
      [scale, scale * 1.001, scale * 1.1011],
      [scale, scale * 1.001],
      [scale],
    ])
    for tail in [1.0, 1.0000000000000002, 1.1] {
      for factors in [[1.001, 1.1, 1.0], [1.0, 1.1, 1.0], [1.0, 1.0, 1.0]] {
        let p = Pattern::new(factors, tail~)
        let prior = [scale * 2.0, scale * 2.0, scale * 2.0, scale * 2.0]
        for
          e in [
            chain_ladder(t, p),
            bornhuetter_ferguson(t, p, prior),
            benktander(t, p, prior, iterations=3),
            cape_cod(t, p, prior).estimate(),
          ] {
          let payments = e.payments()
          let sums = Array::make(4, 0.0)
          for payment in payments {
            assert_true(payment.amount >= 0.0)
            assert_true(payment.calendar >= 4)
            if !payment.is_tail && factors[payment.age - 1] == 1.0 {
              assert_eq(payment.amount, 0.0)
            }
            sums[payment.origin] += payment.amount
          }
          assert_true(e.reconcile().balanced)
          assert_true(@json.valid(e.to_json()[:]))
          let _ = e.to_csv()
          let calendars = e.calendar_payments()
          let mut total = 0.0
          for payment in calendars {
            total += payment
          }
          let total_reserve = e.total_reserve()
          assert_true(
            (total - total_reserve).abs() <=
            1.0e-12 * (total_reserve + 1.0e-250),
          )
          let discounted = e.discounted_reserves([0.0, 0.0, 0.0, 0.0])
          let projected = e.projected_cumulative(t)
          for i in 0..<4 {
            let reserve = e.origins()[i].reserve
            assert_true(
              (sums[i] - reserve).abs() <= 1.0e-12 * (reserve + 1.0e-250),
            )
            assert_true(
              (discounted[i] - reserve).abs() <= 1.0e-12 * (reserve + 1.0e-250),
            )
            for age in 0..<(4 - i) {
              assert_eq(projected[i][age], t.rows[i][age])
            }
            for age in 1..<projected[i].length() {
              assert_true(projected[i][age] >= projected[i][age - 1])
            }
          }
        }
      }
    }
  }
}

///|
test "maximum geometry retains zero suffix and exact origin budgets" {
  let rows : Array[Array[Double]] = []
  for i in 0..<128 {
    rows.push(Array::make(128 - i, 1.0))
  }
  let t = Triangle::new(rows)
  let factors = Array::make(127, 1.001)
  for age in 63..<127 {
    factors[age] = 1.0
  }
  let e = chain_ladder(t, Pattern::new(factors))
  let sums = Array::make(128, 0.0)
  for payment in e.payments() {
    assert_true(payment.amount >= 0.0)
    if payment.age >= 64 {
      assert_eq(payment.amount, 0.0)
    }
    sums[payment.origin] += payment.amount
  }
  for i in 0..<128 {
    close(sums[i], e.origins()[i].reserve)
  }
  assert_true(e.reconcile().balanced)
  assert_true(@json.valid(e.to_json()[:]))
}
