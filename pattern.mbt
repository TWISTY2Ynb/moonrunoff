///|
/// Immutable selected age-to-age factors and one final tail multiplier.
struct Pattern {
  factors : Array[Double]
  growth : Array[Double]
  tail : Double
  cdf : Array[Double]
  excess : Array[Double]
  reported : Array[Double]
}

///|
pub fn Pattern::new(
  factors : Array[Double],
  tail~ : Double = 1.0,
) -> Pattern raise RunoffError {
  check_factor_count(factors)
  make_pattern(factors, factors.map(fn(f) { f - 1.0 }), tail)
}

///|
fn check_factor_count(factors : Array[Double]) -> Unit raise RunoffError {
  if factors.length() < 1 || factors.length() > 127 {
    raise Shape("pattern requires 1..127 factors")
  }
}

///|
// A displayed factor can be one even though selection retained a small gain.
fn factor_units(f : Double, growth : Double) -> BigInt {
  if growth == f - 1.0 {
    binary_units(f)
  } else {
    binary_units(1.0) + binary_units(growth)
  }
}

///|
// Round 2^scale / product directly, not the reciprocal of the rounded CDF.
// One extra quotient bit suffices: an exact midpoint would require a
// power-of-two product, whose reciprocal is itself representable here.
fn reported_share(product : BigInt, scale : Int32) -> Double raise RunoffError {
  let places = (product.bit_length() - scale + 52).min(1074)
  let twice = (1N << (scale + places + 1)) / product
  rounded_units((twice + 1N) >> 1 << (1074 - places), 1074)
}

///|
fn make_pattern(
  factors : Array[Double],
  growth : Array[Double],
  tail : Double,
  tail_growth? : Double,
) -> Pattern raise RunoffError {
  if growth.length() != factors.length() {
    raise Shape("growth count differs from factor count")
  }
  check_factor_count(factors)
  nonnegative(tail, "tail must be finite")
  if tail < 1.0 {
    raise Value("tail must be at least one")
  }
  let tail_delta = tail_growth.unwrap_or(tail - 1.0)
  check_growth(tail, tail_delta)
  let cdf = Array::make(factors.length() + 1, tail)
  let excess = Array::make(factors.length() + 1, tail_delta)
  // Keep one exact suffix product. Strip powers of two as we go; the
  // triangle limit bounds this to 128 binary64 factors including the tail.
  let mut product = factor_units(tail, tail_delta)
  let mut scale = 1074
  let reported = Array::make(
    factors.length() + 1,
    reported_share(product, scale),
  )
  let mut age = factors.length() - 1
  while age >= 0 {
    nonnegative(factors[age], "factor must be finite")
    if factors[age] < 1.0 {
      raise Value("factor must be at least one")
    }
    check_growth(factors[age], growth[age])
    let units = factor_units(factors[age], growth[age])
    let strip = units.ctz().min(1074)
    product = product * (units >> strip)
    scale += 1074 - strip
    cdf[age] = rounded_units(product, scale)
    excess[age] = rounded_units(product - (1N << scale), scale)
    reported[age] = reported_share(product, scale)
    age = age - 1
  }
  {
    factors: factors.copy(),
    growth: growth.copy(),
    tail,
    cdf,
    excess,
    reported,
  }
}

///|
// A growth value may have a finer binary spacing than its displayed
// factor even above two. Retain it whenever the two roundings agree.
fn compatible_growth(factor : Double, gain : Double) -> Double {
  if 1.0 + gain == factor {
    gain
  } else {
    factor - 1.0
  }
}

///|
fn check_growth(factor : Double, growth : Double) -> Unit raise RunoffError {
  nonnegative(growth, "factor growth must be finite and nonnegative")
  if growth != factor - 1.0 && 1.0 + growth != factor {
    raise Value("factor growth disagrees with factor")
  }
}

///|
fn Pattern::tail_growth(self : Pattern) -> Double {
  self.excess[self.order() - 1]
}

///|
/// Fit a pattern directly so selection never loses sub-ulp growth to display rounding.
pub fn Pattern::fit(
  triangle : Triangle,
  average~ : Average = Volume,
  tail~ : Double = 1.0,
  recent~ : Int32 = 0,
  excluded~ : Array[(Int32, Int32)] = [],
  overrides~ : Array[(Int32, Double)] = [],
) -> Pattern raise RunoffError {
  fit_pattern(triangle, average~, tail~, recent~, excluded~, overrides~).0
}

///|
fn fit_pattern(
  triangle : Triangle,
  average~ : Average,
  tail~ : Double,
  recent~ : Int32,
  excluded~ : Array[(Int32, Int32)],
  overrides~ : Array[(Int32, Double)],
) -> (Pattern, Array[FactorStat], Map[(Int32, Int32), Bool]) raise RunoffError {
  let (stats, growth, omit) = select_growth(
    triangle,
    average~,
    recent~,
    excluded~,
    overrides~,
  )
  let pattern = make_pattern(stats.map(fn(s) { s.factor }), growth, tail)
  (pattern, stats, omit)
}

///|
pub fn Pattern::factors(self : Pattern) -> Array[Double] {
  self.factors.copy()
}

///|
pub fn Pattern::tail(self : Pattern) -> Double {
  self.tail
}

///|
pub fn Pattern::cumulative_factors(self : Pattern) -> Array[Double] {
  self.cdf.copy()
}

///|
pub fn Pattern::order(self : Pattern) -> Int32 {
  self.cdf.length()
}

///|
pub fn Pattern::reported_fraction(
  self : Pattern,
  age : Int32,
) -> Double raise RunoffError {
  if age < 0 || age >= self.order() {
    raise Shape("age outside pattern")
  }
  self.reported[age]
}
