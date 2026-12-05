///|
#derive(Debug)
pub(all) struct Payment {
  origin : Int32
  age : Int32
  calendar : Int32
  amount : Double
  is_tail : Bool
}

///|
pub extend Payment with @debug.Debug::{to_repr}

///|
/// Allocates each method's reserve by remaining pattern weights.
/// Tail is a separate final period (age=order), not observed development.
pub fn Estimate::payments(self : Estimate) -> Array[Payment] raise RunoffError {
  let out : Array[Payment] = []
  let p = self.pattern
  for row in self.origins {
    let reported = 1.0 / p.cdf[row.age]
    let remaining = 1.0 - reported
    if remaining == 0.0 {
      if row.reserve != 0.0 {
        raise Numerical("nonzero reserve with fully reported pattern")
      }
      continue
    }
    let mut unallocated = row.reserve
    let mut previous = reported
    for age in (row.age + 1)..<p.order() {
      let fraction = 1.0 / p.cdf[age]
      // Conditional weights spend only the remaining budget. In particular,
      // an exact zero-weight period must never absorb negative rounding drift.
      let amount = if fraction == previous {
        0.0
      } else if fraction == 1.0 {
        unallocated
      } else {
        checked(
          unallocated * ((fraction - previous) / (1.0 - previous)),
          "payment overflow",
        )
      }
      if amount < 0.0 || amount > unallocated {
        raise Numerical("payment outside remaining reserve")
      }
      unallocated = checked(unallocated - amount, "remaining reserve overflow")
      out.push({
        origin: row.origin,
        age,
        calendar: row.origin + age,
        amount,
        is_tail: false,
      })
      previous = fraction
    }
    if p.tail > 1.0 {
      out.push({
        origin: row.origin,
        age: p.order(),
        calendar: row.origin + p.order(),
        amount: unallocated,
        is_tail: true,
      })
    } else if unallocated != 0.0 {
      raise Numerical("unallocated reserve after final development")
    }
  }
  out
}

///|
pub fn Estimate::calendar_payments(
  self : Estimate,
) -> Array[Double] raise RunoffError {
  let total = Array::make(self.pattern.order() * 2, 0.0)
  for p in self.payments() {
    total[p.calendar] = checked(
      total[p.calendar] + p.amount,
      "calendar payment overflow",
    )
  }
  total
}
