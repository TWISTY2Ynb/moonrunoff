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
// For the next factor f and the following CDF g the current and future
// shares are (f-1) : f(g-1). Compute the smaller share directly so neither
// a near-unit factor nor a tiny tail disappears in a subtraction.
fn Pattern::allocate(
  self : Pattern,
  age : Int32,
  budget : Double,
) -> (Double, Double) raise RunoffError {
  let f = self.factors[age - 1]
  let now = self.growth[age - 1]
  if now == 0.0 || budget == 0.0 {
    return (0.0, budget)
  }
  if self.excess[age] == 0.0 {
    return (budget, 0.0)
  }
  let later = f * self.excess[age]
  let small = now.min(later)
  let total = self.excess[age - 1]
  let amount = if small < 1.0e-280 && total > 1.0e-125 {
    // A tiny gain can be meaningful when applied to a large reserve.
    // Shift before either the ratio or the later-share product rounds.
    let shift = 1.3407807929942597e154
    let weight = if now <= later {
      now * shift
    } else {
      f * (self.excess[age] * shift)
    }
    budget * weight / total / shift
  } else if small < 1.0 && total > 1.0 {
    // Multiplying first avoids an underflowing weight when the CDF is huge.
    budget * small / total
  } else {
    budget * (small / total)
  }
  if !finite(amount) || amount <= 0.0 || amount > budget {
    raise Numerical("payment outside representable remaining budget")
  }
  if now <= later {
    (amount, budget - amount)
  } else {
    (budget - amount, amount)
  }
}

///|
/// Allocates each method's reserve by remaining pattern weights.
/// Tail is a separate final period (age=order), not observed development.
pub fn Estimate::payments(self : Estimate) -> Array[Payment] raise RunoffError {
  let out : Array[Payment] = []
  let p = self.pattern
  for row in self.origins {
    if p.excess[row.age] == 0.0 {
      continue
    }
    let mut unallocated = row.reserve
    for age in (row.age + 1)..<p.order() {
      let (amount, rest) = p.allocate(age, unallocated)
      unallocated = rest
      out.push({
        origin: row.origin,
        age,
        calendar: row.origin + age,
        amount,
        is_tail: false,
      })
    }
    if p.tail_growth() > 0.0 {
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
