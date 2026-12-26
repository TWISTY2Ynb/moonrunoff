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
    let mut prefix = 0N
    let mut previous = 0.0
    let result : Array[Double] = []
    for x in row {
      nonnegative(x, "increments must be finite and nonnegative")
      if x > 0.0 {
        let delta = binary_units(x)
        let next = checked(
          prefix_value(prefix, delta),
          "increment accumulation overflow",
        )
        if next <= previous {
          raise Numerical("increment lost during accumulation")
        }
        prefix += delta
        previous = next
      }
      result.push(previous)
    }
    cumulative.push(result)
  }
  {
    rows: cumulative,
    source_increments: Some(rows.map(fn(row) { row.copy() })),
  }
}

///|
// Keep the whole observed prefix, not the rounded previous cell. Only
// dominant increments need an upward tie to invert rounded subtraction.
fn prefix_value(prefix : BigInt, delta : BigInt) -> Double {
  rounded_magnitude(
    prefix + delta,
    1074,
    if delta > prefix {
      Upward
    } else {
      ToEven
    },
  )
}

///|
// An ordinary adjacent difference usually reconstructs the observation.
// Otherwise compensate for the exact prefix residual. The needed positive
// difference has no coarser spacing than the target. When equally spaced,
// a midpoint rounds down here and back up in prefix_value.
fn incremental_row(row : Array[Double]) -> Array[Double] {
  let out : Array[Double] = []
  let mut previous = 0.0
  let mut prefix = 0N
  for current in row {
    if current == previous {
      out.push(0.0)
    } else {
      let direct = current - previous
      let units = binary_units(direct)
      if prefix_value(prefix, units) == current {
        out.push(direct)
        prefix += units
      } else {
        let delta = rounded_magnitude(
          binary_units(current) - prefix,
          1074,
          Downward,
        )
        out.push(delta)
        prefix += binary_units(delta)
      }
      previous = current
    }
  }
  out
}

///|
/// Return independent rows; retain original increments when supplied.
pub fn Triangle::incremental(self : Triangle) -> Array[Array[Double]] {
  match self.source_increments {
    Some(rows) => rows.map(fn(row) { row.copy() })
    None => self.rows.map(incremental_row)
  }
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
  let slice = fn(rows : Array[Array[Double]]) {
    Array::makei(n, fn(i) { Array::makei(n - i, fn(j) { rows[i][j] }) })
  }
  {
    rows: slice(self.rows),
    source_increments: self.source_increments.map(slice),
  }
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
  let out = Array::make(self.order(), 0N)
  for i, row in self.incremental() {
    for j, x in row {
      out[i + j] += binary_units(x)
    }
  }
  rounded_totals(out, "calendar total overflow")
}

///|
/// Development-period observed incremental sums; each period has fewer origins.
pub fn Triangle::development_totals(
  self : Triangle,
) -> Array[Double] raise RunoffError {
  let out = Array::make(self.order(), 0N)
  for row in self.incremental() {
    for j, x in row {
      out[j] += binary_units(x)
    }
  }
  rounded_totals(out, "development total overflow")
}
