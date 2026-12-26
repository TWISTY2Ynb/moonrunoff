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
// Near one, use the independently rounded reported share. For a very
// large CDF, divide directly so a subnormal reciprocal cannot lose bits.
fn Pattern::adjust_exposure(
  self : Pattern,
  age : Int32,
  value : Double,
) -> Double {
  if self.cdf[age] < 2.0 {
    value * self.reported[age]
  } else {
    value / self.cdf[age]
  }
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
  let mut paid = 0.0
  let mut adjusted_exposure = 0.0
  for i in 0..<triangle.order() {
    if exposure[i] <= 0.0 {
      raise Value("exposure must be strictly positive")
    }
    let age = triangle.order() - i - 1
    paid = checked(paid + triangle.rows[i][age], "Cape Cod paid overflow")
    adjusted_exposure = checked(
      adjusted_exposure + pattern.adjust_exposure(age, exposure[i]),
      "adjusted exposure overflow",
    )
  }
  // In the subnormal range even a material share can round to zero. Move
  // the numerator and every exposure together by an exact power of two.
  let scale = if adjusted_exposure < 1.0e-280 {
    1.3407807929942597e154
  } else {
    1.0
  }
  if scale > 1.0 {
    adjusted_exposure = 0.0
    for i in 0..<triangle.order() {
      let age = triangle.order() - i - 1
      adjusted_exposure += pattern.adjust_exposure(age, exposure[i] * scale)
    }
  }
  let denominator = adjusted_exposure
  adjusted_exposure = denominator / scale
  if adjusted_exposure <= 0.0 {
    raise Numerical("adjusted exposure underflow")
  }
  let rate = checked(paid * scale / denominator, "Cape Cod rate overflow")
  if paid > 0.0 && rate < 2.2250738585072014e-308 {
    raise Numerical("Cape Cod rate underflow")
  }
  let prior : Array[Double] = []
  for x in exposure {
    prior.push(checked_product(x, rate, "Cape Cod prior"))
  }
  let estimate = prior_estimate(triangle, pattern, prior, "cape-cod")
  { rate, adjusted_exposure, estimate, }
}
