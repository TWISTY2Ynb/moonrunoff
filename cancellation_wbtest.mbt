///|
test "opposing stress factors preserve equal products and tiny differences" {
  let b = 1152921504606846976.0
  let t = Triangle::new([[0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0], [b]])
  let p = Pattern::new([1.2, 1.1, 1.25])
  let q = Pattern::new([1.25, 1.2, 1.1])
  // Only the youngest row contributes. A permutation has the identical CDF.
  assert_eq(compare_stress(t, p, q).change, 0.0)
  assert_eq(compare_stress(t, q, p).change, 0.0)
  let u = Triangle::new([[0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [2.0, 2.0], [b]])
  let want = 2.0 * 1.1 * (1.2 - 1.25)
  assert_eq(compare_stress(u, p, q).change, want)
  assert_eq(compare_stress(u, q, p).change, -want)
}

///|
test "downward stress retains a positive product excess even at the rounding midpoint" {
  let b = 9007199254740992.0
  let t = Triangle::new([[0.0, 0.0], [b]])
  // 1.5 * (6004799503160662 / 2^53) is exactly 1 + 2^-53.
  let p = stress_pattern(Pattern::new([1.5]), [6004799503160662.0 / b])
  for q in [p, Pattern::from_json(p.to_json())] {
    assert_eq(chain_ladder(t, q).total_reserve(), 1.0)
    assert_eq(compare_stress(t, Pattern::new([1.0]), q).change, 1.0)
  }
}

///|
test "backtest bias retains more than one level of cancellation" {
  let cells : Array[HoldoutCell] = []
  for i, error in [1.0e40, 1.0e20, 1.0, -1.0e20, -1.0e40] {
    cells.push({
      cutoff: 5,
      origin: i + 1,
      age: 5 - i,
      predicted: error.max(0.0),
      observed: (-error).max(0.0),
      error,
    })
  }
  assert_eq(backtest_score(cells).bias, 0.2)
  assert_eq(
    backtest_score([cells[4], cells[1], cells[3], cells[0], cells[2]]).bias,
    0.2,
  )
}

///|
test "discounting tiny cumulative weights does not round before applying cash" {
  let t = Triangle::new([[0.0, 0.0], [1.0e307]])
  let e = chain_ladder(t, Pattern::new([1.0], tail=2.0))
  // The second cash flow is 1e307, its present value about 1e-16.
  let want = 1.0e307 / 1.0e200 / 1.0e123
  for rates in [[1.0e200, 1.0e123], [1.0e123, 1.0e200]] {
    assert_true((e.discounted_reserves(rates)[1] / want - 1.0).abs() < 1.0e-14)
  }
}

///|
test "a stress on tail uses the same growth precision as development" {
  let b = 9007199254740992.0
  let t = Triangle::new([[0.0, b], [0.0]])
  let base = Pattern::new([1.0])
  let p = stress_pattern(
    Pattern::new([1.0], tail=1.5),
    [1.0],
    tail_multiplier=6004799503160662.0 / b,
  )
  for q in [p, Pattern::from_json(p.to_json())] {
    let e = chain_ladder(t, q)
    assert_eq(e.total_reserve(), 1.0)
    assert_eq(compare_stress(t, base, q).change, 1.0)
    assert_true(e.payments()[0].is_tail)
    assert_eq(e.payments()[0].amount, 1.0)
    assert_eq(e.projected_cumulative(t)[0].length(), 3)
  }
}

///|
test "stress keeps jointly rounded growth and display consistent" {
  let f = 1.820190184433831
  let m = 1.074093773559269
  let p = stress_pattern(Pattern::new([f], tail=f), [m], tail_multiplier=m)
  for q in [p, Pattern::from_json(p.to_json())] {
    assert_eq(q.growth[0], 0.9550549437940755)
    assert_eq(q.tail_growth(), 0.9550549437940755)
    assert_eq(q.factors()[0], q.tail())
  }
  for
    text in [
      "{\"factors\":[1],\"tail\":1,\"tail_excess\":-1e-17}", "{\"factors\":[1],\"tail\":1,\"tail_excess\":0.2}",
      "{\"factors\":[1],\"tail\":1,\"tail_excess\":null}",
    ] {
    assert_true(
      try {
        ignore(Pattern::from_json(text))
        false
      } catch {
        _ => true
      },
    )
  }
}

///|
test "binary conversion ties, subnormals, carry, finite endpoints and overflow" {
  let tiny = 1L.reinterpret_as_double()
  let high = 1.7976931348623157e308
  for v in [tiny, 2.2250738585072014e-308, 0.25, 1.0, 1.0000000000000002, high] {
    assert_eq(rounded_units(binary_units(v), 1074), v)
    assert_eq(rounded_units(binary_units(-v) << 71, 1145), -v)
  }
  assert_eq(rounded_units(3N, 1075), tiny * 2.0)
  assert_eq(rounded_units(5N, 1075), tiny * 2.0)
  assert_eq(rounded_units((1N << 1074) + (1N << 1021), 1074), 1.0)
  assert_eq(
    rounded_units((1N << 1074) + (1N << 1021) + 1N, 1074),
    1.0000000000000002,
  )
  assert_eq(rounded_units((1N << 1075) - (1N << 1021), 1074), 2.0)
  for (value, scale) in [(binary_units(high) + (1N << 2044), 1074), (1N, 1075)] {
    assert_true(
      try {
        ignore(rounded_units(value, scale))
        false
      } catch {
        Numerical(_) => true
        _ => false
      },
    )
  }
}

///|
test "maximum pair selection leaves only the intended observations" {
  let rows : Array[Array[Double]] = []
  let omitted : Array[(Int32, Int32)] = []
  for i in 0..<128 {
    rows.push(Array::makei(128 - i, j => (i + j + 1).to_double()))
    for j in 0..<(127 - i) {
      if i + j != 126 {
        omitted.push((i, j))
      }
    }
  }
  let t = Triangle::new(rows)
  let stats = selected_factors(t, excluded=omitted, average=Regression)
  for stat in stats {
    assert_eq(stat.pairs, 1)
    assert_eq(stat.factor, 128.0 / 127.0)
  }
  omitted.push(omitted[0])
  assert_true(
    try {
      ignore(selected_factors(t, excluded=omitted))
      false
    } catch {
      Selection(_) => true
      _ => false
    },
  )
}

///|
test "triangle transformations must not silently flatten positive development" {
  let a = Triangle::new([[1.5000000000000004, 1.5000000000000007], [3.0]])
  let b = Triangle::new([[1.0e20, 1.0e20], [0.0]])
  for i in 0..<4 {
    assert_true(
      try {
        ignore(
          match i {
            0 => a.scale(1.5)
            1 => a.restate([1.5, 1.0])
            2 => a.combine(b)
            _ => b.combine(a)
          },
        )
        false
      } catch {
        Numerical(_) => true
        _ => false
      },
    )
  }
  assert_eq(a.restate([0.0, 1.0]).latest(), [0.0, 3.0])
  assert_eq(b.combine(b).at(0, 1), 2.0e20)
  assert_eq(a.scale(2.0).at(0, 1), 3.0000000000000013)
}

///|
test "nonzero errors and changes do not masquerade as exact zeros" {
  let t = Triangle::new([[1.0e300, 1.0e300], [1.0e-100]])
  let p = Pattern::new([2.0], tail=1.5)
  assert_true(
    try {
      ignore(factor_sensitivity(t, p))
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
  let cells : Array[HoldoutCell] = [
    {
      cutoff: 2,
      origin: 1,
      age: 2,
      predicted: 1.0e300,
      observed: 1.0e300,
      error: 0.0,
    },
    {
      cutoff: 2,
      origin: 2,
      age: 1,
      predicted: 1.0e-100,
      observed: 0.0,
      error: 1.0e-100,
    },
  ]
  assert_true(
    try {
      ignore(backtest_score(cells))
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
  let tiny = 1L.reinterpret_as_double()
  let u = Triangle::new([[0.0, 0.0, tiny], [0.0, 0.0], [0.0]])
  assert_true(
    try {
      ignore(fit_summary(u, Pattern::new([1.0, 1.0])))
      false
    } catch {
      Numerical(_) => true
      _ => false
    },
  )
}

///|
test "cashflow weights retain tiny positive growth before scaling by a large payment" {
  let p = Pattern::from_json(
    "{\"factors\":[1],\"factor_excess\":[5e-324],\"tail\":1.75}",
  )
  let e = chain_ladder(Triangle::new([[0.0, 0.0], [1.0e300]]), p)
  let want = 1L.reinterpret_as_double() * 1.0e300
  let payments = e.payments()
  assert_eq(payments.length(), 3)
  assert_eq(payments[0].amount, 0.0)
  assert_true(
    payments[1].origin == 1 && payments[1].age == 1 && !payments[1].is_tail,
  )
  assert_true((payments[1].amount / want - 1.0).abs() < 1.0e-14)
}
