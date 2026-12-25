///|
/// Immutable selected age-to-age factors and one final tail multiplier.
struct Pattern {
  factors : Array[Double]
  growth : Array[Double]
  tail : Double
  cdf : Array[Double]
  excess : Array[Double]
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
  let mut age = factors.length() - 1
  while age >= 0 {
    nonnegative(factors[age], "factor must be finite")
    if factors[age] < 1.0 {
      raise Value("factor must be at least one")
    }
    check_growth(factors[age], growth[age])
    cdf[age] = checked(
      cdf[age + 1] * factors[age],
      "cumulative factor overflow",
    )
    // Compute CDF - 1 without cancelling small developments near unity.
    excess[age] = if cdf[age] < 2.0 {
      growth[age] + factors[age] * excess[age + 1]
    } else {
      cdf[age] - 1.0
    }
    age = age - 1
  }
  { factors: factors.copy(), growth: growth.copy(), tail, cdf, excess, }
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
pub fn Pattern::fit(
  triangle : Triangle,
  average~ : Average = Volume,
  tail~ : Double = 1.0,
) -> Pattern raise RunoffError {
  let (stats, growth, _) = select_growth(triangle, average~)
  make_pattern(stats.map(fn(s) { s.factor }), growth, tail)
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
  1.0 / self.cdf[age]
}

///|
fn predict_pair(base : Double, factor : Double, growth : Double) -> Double {
  if growth < 1.0 {
    base + base * growth
  } else {
    base * factor
  }
}
