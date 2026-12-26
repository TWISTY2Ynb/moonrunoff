///|
struct CapeCodResult {
  rate : Double
  adjusted_exposure : Double
  estimate : Estimate
}

///|
pub fn CapeCodResult::rate(self : CapeCodResult) -> Double {
  self.rate
}

///|
pub fn CapeCodResult::adjusted_exposure(self : CapeCodResult) -> Double {
  self.adjusted_exposure
}

///|
pub fn CapeCodResult::estimate(self : CapeCodResult) -> Estimate {
  self.estimate
}

///|
// Round a nonnegative rational directly. One extra binary place plus a
// sticky bit preserves exact halfway cases even at the subnormal boundary.
fn cape_ratio(
  num : BigInt,
  den : BigInt,
  context : String,
) -> Double raise RunoffError {
  let shifted = num << 1075
  let quotient = shifted / den
  let sticky = if quotient * den == shifted { 0N } else { 1N }
  let value = rounded_magnitude((quotient << 1) + sticky, 1076, ToEven)
  if !finite(value) || (value == 0.0 && !num.is_zero()) {
    raise Numerical(context)
  }
  value
}

///|
/// Exposures share one unit and must be positive. Rate is fitted to paid claims.
pub fn cape_cod(
  triangle : Triangle,
  pattern : Pattern,
  exposure : Array[Double],
) -> CapeCodResult raise RunoffError {
  compatible(triangle, pattern)
  validate_prior(exposure, triangle.order())
  let mut paid_units = 0N
  // Combine all reported shares over the common product of development
  // factors. Strip powers of two as in make_pattern. Each new exposure
  // enters before its own factor; the common tail divides every share.
  let last = triangle.order() - 1
  let mut weighted = 0N
  let mut product = 1N
  let mut places = 0
  for i, x in exposure {
    if x <= 0.0 {
      raise Value("exposure must be strictly positive")
    }
    let age = last - i
    paid_units += binary_units(triangle.rows[i][age])
    if i > 0 {
      let f = factor_units(pattern.factors[age], pattern.growth[age])
      let strip = f.ctz().min(1074)
      let coeff = f >> strip
      weighted *= coeff
      product *= coeff
      places += 1074 - strip
    }
    weighted += binary_units(x) << places
  }
  let _ = rounded_sum(paid_units, "Cape Cod paid overflow")
  let den = product * factor_units(pattern.tail, pattern.tail_growth())
  let adjusted_exposure = cape_ratio(
    weighted, den, "adjusted exposure outside Double range",
  )
  let rate = cape_ratio(
    paid_units * den,
    weighted << 1074,
    "Cape Cod rate outside Double range",
  )
  if !paid_units.is_zero() && rate < 2.2250738585072014e-308 {
    raise Numerical("Cape Cod rate underflow")
  }
  let prior : Array[Double] = []
  for x in exposure {
    prior.push(checked_product(x, rate, "Cape Cod prior"))
  }
  let estimate = prior_estimate(triangle, pattern, prior, "cape-cod")
  { rate, adjusted_exposure, estimate, }
}
