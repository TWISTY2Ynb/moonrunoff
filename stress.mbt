///|
#derive(Debug)
pub(all) struct StressResult {
  name : String
  base_reserve : Double
  stressed_reserve : Double
  change : Double
  relative_change : Double?
}

///|
pub extend StressResult with @debug.Debug::{to_repr}

///|
/// Multipliers apply to age-to-age factors (not reserves). Tail stays explicit.
pub fn stress_pattern(
  pattern : Pattern,
  multipliers : Array[Double],
  tail_multiplier~ : Double = 1.0,
) -> Pattern raise RunoffError {
  if multipliers.length() != pattern.factors.length() {
    raise Shape("stress factor count differs from pattern")
  }
  let xs : Array[Double] = []
  let growth : Array[Double] = []
  for i in 0..<multipliers.length() {
    let (f, g) = stressed_factor(
      pattern.factors[i],
      pattern.growth[i],
      multipliers[i],
    )
    xs.push(f)
    growth.push(g)
  }
  let (tail, tail_growth) = stressed_factor(
    pattern.tail,
    pattern.tail_growth(),
    tail_multiplier,
  )
  make_pattern(xs, growth, tail, tail_growth~)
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
fn stressed_factor(
  f : Double,
  growth : Double,
  m : Double,
) -> (Double, Double) raise RunoffError {
  nonnegative(m, "stress multiplier must be finite and nonnegative")
  if m == 1.0 {
    return (f, growth)
  }
  let product = factor_units(f, growth) * binary_units(m)
  let gain = product - (1N << 2148)
  if gain < 0N {
    // Keep the established Double boundary for reciprocal multipliers.
    if f * m == 1.0 {
      return (1.0, 0.0)
    }
    raise Value("stressed factor must be at least one")
  }
  // Round the gain first near one, just like selection. Independently
  // rounding both quantities can put them on opposite sides of a tie.
  if gain < 1N << 2148 {
    let g = rounded_units(gain, 2148)
    (1.0 + g, g)
  } else {
    let factor = rounded_units(product, 2148)
    (factor, factor - 1.0)
  }
}

///|
// Evaluate both portfolio ultimates by Horner's rule from the youngest
// origin. Common binary scaling keeps cancellation exact across both
// factors and origins. Strip shared powers of two at each step.
fn scenario_difference(
  t : Triangle,
  base : Pattern,
  alt : Pattern,
) -> Double raise RunoffError {
  let mut left = 0N
  let mut right = 0N
  let mut scale = 1074
  for age in 0..<t.order() {
    let paid = binary_units(t.rows[t.order() - 1 - age][age]) << (scale - 1074)
    let (a, b) = if age == t.order() - 1 {
      (
        factor_units(base.tail, base.tail_growth()),
        factor_units(alt.tail, alt.tail_growth()),
      )
    } else {
      (
        factor_units(base.factors[age], base.growth[age]),
        factor_units(alt.factors[age], alt.growth[age]),
      )
    }
    let strip = a.ctz().min(b.ctz()).min(1074)
    left = (left + paid) * (a >> strip)
    right = (right + paid) * (b >> strip)
    scale += 1074 - strip
  }
  rounded_units(right - left, scale)
}

///|
pub fn compare_stress(
  triangle : Triangle,
  base : Pattern,
  stressed : Pattern,
  name~ : String = "scenario",
) -> StressResult raise RunoffError {
  let original = chain_ladder(triangle, base)
  let scenario = chain_ladder(triangle, stressed)
  let before = original.total_reserve()
  let after = scenario.total_reserve()
  stress_result(
    name,
    before,
    after,
    if before == 0.0 || after == 0.0 {
      after - before
    } else {
      scenario_difference(triangle, base, stressed)
    },
  )
}

///|
fn stress_result(
  name : String,
  base_reserve : Double,
  stressed_reserve : Double,
  change : Double,
) -> StressResult raise RunoffError {
  if name.length() == 0 || name.length() > 128 {
    raise Value("scenario name requires 1..128 code units")
  }
  nonnegative(base_reserve, "base reserve must be finite nonnegative")
  nonnegative(stressed_reserve, "stressed reserve must be finite nonnegative")
  // Two independently rounded totals need not reproduce the unrounded change.
  let gap = stressed_reserve - base_reserve
  let tolerance = base_reserve.max(stressed_reserve) * 6.0e-14
  if !finite(change) ||
    (gap - change).abs() > tolerance ||
    ((base_reserve == 0.0 || stressed_reserve == 0.0) && gap != change) {
    raise Value("inconsistent stress change")
  }
  {
    name,
    base_reserve,
    stressed_reserve,
    change,
    relative_change: if base_reserve == 0.0 {
      None
    } else {
      Some(checked_ratio(change, base_reserve, "stress relative change"))
    },
  }
}

///|
/// One-at-a-time upward factor shocks, preserving the base pattern.
pub fn factor_sensitivity(
  triangle : Triangle,
  pattern : Pattern,
  shock~ : Double = 0.01,
) -> Array[StressResult] raise RunoffError {
  nonnegative(shock, "sensitivity shock must be finite nonnegative")
  if shock > 0.0 && 1.0 + shock == 1.0 {
    raise Numerical("positive shock rounded away")
  }
  let base = chain_ladder(triangle, pattern)
  let total = base.total_reserve()
  let out : Array[StressResult] = []
  for age in 0..<pattern.factors.length() {
    // A single changed factor affects each eligible ultimate exactly once.
    // Use the requested shock itself, not (1 + shock) - 1.
    let change : SignedSum = { sum: 0.0, correction: 0.0, }
    for row in base.origins {
      if row.age <= age {
        let delta = checked_product(row.ultimate, shock, "sensitivity change")
        ignore(checked(row.ultimate + delta, "stressed ultimate overflow"))
        ignore(
          checked(pattern.cdf[row.age] * (1.0 + shock), "stressed CDF overflow"),
        )
        change.add(delta)
      }
    }
    let amount = change.value()
    let scenario = checked(total + amount, "stressed total overflow")
    out.push(stress_result("age-\{age}", total, scenario, amount))
  }
  out
}
