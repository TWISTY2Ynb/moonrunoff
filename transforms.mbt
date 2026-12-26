///|
/// Construct from nonnegative incremental observations, checking accumulation.
pub fn Triangle::from_incremental(
  rows : Array[Array[Double]],
) -> Triangle raise RunoffError {
  let n = rows.length()
  if n < 2 || n > 128 {
    raise Shape("triangle order must be 2..128")
  }
  let cumulative : Array[Array[Double]] = []
  for i, row in rows {
    if row.length() != n - i {
      raise Shape("row length must equal order minus origin index")
    }
    let mut sum = 0.0
    let result : Array[Double] = []
    for x in row {
      nonnegative(x, "increments must be finite and nonnegative")
      let next = add_increment(sum, x)
      if x > 0.0 && next == sum {
        raise Numerical("increment lost during accumulation")
      }
      sum = next
      result.push(sum)
    }
    cumulative.push(result)
  }
  Triangle::new(cumulative)
}

///|
// At an exact midpoint, rounding both subtraction and addition to even
// can map two adjacent cumulative observations to the same increment.
// Choose the lower difference and the upper sum on those ties only.
// FastTwoSum recovers the signed rounding error of the larger operand
// plus/minus the smaller one; adjacent spacing can change at powers of 2.
fn observed_increment(previous : Double, current : Double) -> Double {
  let delta = current - previous
  if delta > previous {
    let overshoot = previous - (current - delta)
    if overshoot > 0.0 {
      let lower = (delta.reinterpret_as_int64() - 1L).reinterpret_as_double()
      if overshoot * 2.0 == delta - lower {
        return lower
      }
    }
  }
  delta
}

///|
fn add_increment(previous : Double, delta : Double) -> Double raise RunoffError {
  let sum = checked(previous + delta, "increment accumulation overflow")
  if delta > previous {
    let missing = previous - (sum - delta)
    if missing > 0.0 {
      let upper = (sum.reinterpret_as_int64() + 1L).reinterpret_as_double()
      if missing * 2.0 == upper - sum {
        return upper
      }
    }
  }
  sum
}

///|
/// Convert cumulative data to independent incremental rows.
pub fn Triangle::incremental(self : Triangle) -> Array[Array[Double]] {
  self.rows.map(fn(row) {
    let out : Array[Double] = []
    for j in 0..<row.length() {
      out.push(
        if j == 0 {
          row[j]
        } else {
          observed_increment(row[j - 1], row[j])
        },
      )
    }
    out
  })
}

///|
/// Historical valuation: retain only origin+age<=calendar. No future leakage.
pub fn Triangle::at_calendar(
  self : Triangle,
  calendar : Int32,
) -> Triangle raise RunoffError {
  if calendar < 1 || calendar >= self.order() {
    raise Shape("historical calendar must be 1..order-1")
  }
  let n = calendar + 1
  Triangle::new(
    Array::makei(n, fn(i) { Array::makei(n - i, fn(j) { self.rows[i][j] }) }),
  )
}

///|
/// Scale all observations. Zero is allowed; factor fitting may then fail.
pub fn Triangle::scale(
  self : Triangle,
  factor : Double,
) -> Triangle raise RunoffError {
  nonnegative(factor, "scale must be finite and nonnegative")
  self.restate(Array::make(self.order(), factor))
}

///|
/// Calendar-diagonal observed incremental sums, including early diagonals.
pub fn Triangle::calendar_totals(
  self : Triangle,
) -> Array[Double] raise RunoffError {
  let out = Array::make(self.order(), 0.0)
  for i, row in self.incremental() {
    for j, x in row {
      out[i + j] = checked(out[i + j] + x, "calendar total overflow")
    }
  }
  out
}

///|
/// Development-period observed incremental sums; each period has fewer origins.
pub fn Triangle::development_totals(
  self : Triangle,
) -> Array[Double] raise RunoffError {
  let out = Array::make(self.order(), 0.0)
  for row in self.incremental() {
    for j, x in row {
      out[j] = checked(out[j] + x, "development total overflow")
    }
  }
  out
}
