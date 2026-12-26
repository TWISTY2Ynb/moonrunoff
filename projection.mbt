///|
/// Complete cumulative development table, preserving every observed value.
/// Includes an additional tail column only for positive tail growth.
pub fn Estimate::projected_cumulative(
  self : Estimate,
  triangle : Triangle,
) -> Array[Array[Double]] raise RunoffError {
  compatible(triangle, self.pattern)
  let out : Array[Array[Double]] = []
  for origin in 0..<triangle.order() {
    if triangle.rows[origin][triangle.order() - origin - 1] !=
      self.origins[origin].latest {
      raise Value("triangle latest differs from estimate")
    }
    let row = triangle.rows[origin].copy()
    let reserve = self.origins[origin].reserve
    let age = self.origins[origin].age
    let mut remaining = reserve
    let mut spent = 0.0
    for next in (age + 1)..<triangle.order() {
      let (payment, rest) = self.pattern.allocate(next, remaining)
      remaining = rest
      // Settle rounding at the final payment, not a subsequent flat period.
      if remaining == 0.0 {
        row.push(self.origins[origin].ultimate)
      } else {
        spent = (spent + payment).min(reserve)
        row.push(
          checked(
            self.origins[origin].latest + spent,
            "projected cell overflow",
          ),
        )
      }
    }
    if self.pattern.tail_growth() > 0.0 {
      row.push(self.origins[origin].ultimate)
    }
    out.push(row)
  }
  out
}

///|
/// Add portfolios cell-wise before fitting. This does not average fitted factors.
pub fn Triangle::combine(
  self : Triangle,
  other : Triangle,
) -> Triangle raise RunoffError {
  if self.order() != other.order() {
    raise Shape("combined triangles must have matching geometry")
  }
  let rows : Array[Array[Double]] = []
  for i in 0..<self.order() {
    let row : Array[Double] = []
    for age in 0..<(self.order() - i) {
      let left = self.rows[i]
      let right = other.rows[i]
      let value = checked(left[age] + right[age], "combined claims overflow")
      if age > 0 &&
        value == row[age - 1] &&
        (left[age] > left[age - 1] || right[age] > right[age - 1]) {
        raise Numerical("increment lost when combining triangles")
      }
      row.push(value)
    }
    rows.push(row)
  }
  Triangle::new(rows)
}

///|
/// Restate all cumulative claims of an origin by a nonnegative exposure/trend weight.
/// Factors must be refitted explicitly after restatement.
pub fn Triangle::restate(
  self : Triangle,
  weights : Array[Double],
) -> Triangle raise RunoffError {
  if weights.length() != self.order() {
    raise Shape("restatement weight count differs from order")
  }
  let rows : Array[Array[Double]] = []
  for i in 0..<self.order() {
    nonnegative(weights[i], "restatement weights must be finite nonnegative")
    let row : Array[Double] = []
    for age, value in self.rows[i] {
      let amount = checked_product(value, weights[i], "restated claims")
      if age > 0 &&
        weights[i] > 0.0 &&
        amount == row[age - 1] &&
        value > self.rows[i][age - 1] {
        raise Numerical("increment lost during restatement")
      }
      row.push(amount)
    }
    rows.push(row)
  }
  Triangle::new(rows)
}
