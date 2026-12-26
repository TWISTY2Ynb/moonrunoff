///|
#derive(Debug)
pub(all) struct Reconciliation {
  latest : Double
  ultimate : Double
  reserve : Double
  payment_total : Double
  calendar_total : Double
  maximum_origin_error : Double
  tolerance : Double
  balanced : Bool
}

///|
pub extend Reconciliation with @debug.Debug::{to_repr}

///|
/// Independently sums all three result views with a scale-aware tolerance.
/// Overflow remains an error, even when relative tolerances are large.
pub fn Estimate::reconcile(
  self : Estimate,
  relative_tolerance~ : Double = 1.0e-10,
) -> Reconciliation raise RunoffError {
  nonnegative(
    relative_tolerance, "reconciliation tolerance must be finite nonnegative",
  )
  if relative_tolerance > 0.01 {
    raise Value("relative tolerance must not exceed 0.01")
  }
  let by_origin = Array::make(self.origins.length(), 0N)
  let mut payments = 0N
  for payment in self.payments() {
    nonnegative(payment.amount, "payment must be finite nonnegative")
    let units = binary_units(payment.amount)
    payments += units
    by_origin[payment.origin] += units
  }
  let payment_total = rounded_sum(payments, "payment reconciliation overflow")
  let mut calendar = 0N
  for amount in self.calendar_payments() {
    calendar += binary_units(amount)
  }
  let calendar_total = rounded_sum(calendar, "calendar reconciliation overflow")
  let latest = self.total_latest()
  let ultimate = self.total_ultimate()
  let reserve = self.total_reserve()
  let tolerance = checked(
    relative_tolerance * (1.0 + reserve),
    "reconciliation tolerance overflow",
  )
  let mut maximum_origin_error = 0.0
  for row in self.origins {
    let subtotal = rounded_sum(
      by_origin[row.origin],
      "origin reconciliation overflow",
    )
    let error = (subtotal - row.reserve).abs()
    if error > maximum_origin_error {
      maximum_origin_error = error
    }
  }
  // Paid and reserve totals can have very different scales.
  let accounting_tolerance = checked(
    relative_tolerance * (1.0 + ultimate),
    "accounting tolerance overflow",
  )
  let balanced = (ultimate - latest - reserve).abs() <= accounting_tolerance &&
    (payment_total - reserve).abs() <= tolerance &&
    (calendar_total - reserve).abs() <= tolerance &&
    maximum_origin_error <= tolerance
  {
    latest,
    ultimate,
    reserve,
    payment_total,
    calendar_total,
    maximum_origin_error,
    tolerance,
    balanced,
  }
}

///|
/// Origin-level deterministic discounting. Rates are per calendar period,
/// beginning at the first future diagonal (calendar=triangle order).
pub fn Estimate::discounted_reserves(
  self : Estimate,
  forward_rates : Array[Double],
) -> Array[Double] raise RunoffError {
  let n = self.pattern.order()
  if forward_rates.length() != n {
    raise Shape(
      "discount curve requires order forward rates including tail horizon",
    )
  }
  // Store very small discounts in units of 2^-512. Rounding a cumulative
  // factor to a few subnormal bits *before* applying a large payment can
  // change an ordinary present value by a material fraction.
  let shift = 1.3407807929942597e154
  let discounts : Array[(Double, Bool)] = []
  let mut scaled = false
  let mut discount = 1.0
  for rate in forward_rates {
    let _ = checked(rate, "forward rate must be finite")
    if rate <= -1.0 {
      raise Value("forward rates must exceed minus one")
    }
    let divisor = 1.0 + rate
    let next = checked(discount / divisor, "discount factor overflow")
    if !scaled && next < 1.0e-280 {
      discount = discount * shift / divisor
      scaled = true
    } else if scaled && next > 1.0e-100 {
      discount = next / shift
      scaled = false
    } else {
      discount = next
    }
    if discount == 0.0 || (scaled && discount / shift == 0.0) {
      raise Numerical("discount factor underflow")
    }
    discounts.push((discount, scaled))
  }
  let out = Array::make(n, 0N)
  for payment in self.payments() {
    let horizon = payment.calendar - n
    if horizon < 0 || horizon >= n {
      raise Numerical("payment horizon outside discount curve")
    }
    let (weight, shifted) = discounts[horizon]
    let amount = checked_product(payment.amount, weight, "discounted payment")
    let discounted = if shifted {
      checked_product(amount, 1.0 / shift, "discounted payment")
    } else {
      amount
    }
    out[payment.origin] += binary_units(discounted)
  }
  rounded_totals(out, "discounted reserve overflow")
}
