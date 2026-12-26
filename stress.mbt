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
  let g = rounded_units(gain, 2148)
  let factor = if g < 1.0 { 1.0 + g } else { rounded_units(product, 2148) }
  (factor, compatible_growth(factor, g))
}

///|
// Evaluate both portfolio ultimates by Horner's rule from the youngest
// origin. Common binary scaling keeps cancellation exact across both
// factors and origins. Strip shared powers of two at each step.
fn scenario_reserves(
  t : Triangle,
  base : Pattern,
  alt : Pattern,
) -> (Double, Double, Double) raise RunoffError {
  let mut latest = 0N
  let mut left = 0N
  let mut right = 0N
  let mut scale = 1074
  for age in 0..<t.order() {
    let units = binary_units(t.rows[t.order() - 1 - age][age])
    latest += units
    let paid = units << (scale - 1074)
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
  // Round both totals and their difference from the same exact values;
  // summing separately rounded rows could even reverse the displayed sign.
  let paid = latest << (scale - 1074)
  (
    rounded_units(left - paid, scale),
    rounded_units(right - paid, scale),
    rounded_units(right - left, scale),
  )
}

///|
pub fn compare_stress(
  triangle : Triangle,
  base : Pattern,
  stressed : Pattern,
  name~ : String = "scenario",
) -> StressResult raise RunoffError {
  // Preserve the per-origin overflow and underflow checks of both models.
  ignore(chain_ladder(triangle, base))
  ignore(chain_ladder(triangle, stressed))
  let (before, after, change) = scenario_reserves(triangle, base, stressed)
  stress_result(name, before, after, change)
}

///|
// The radius of a binary64 rounding interval is half a step toward
// the exact value. Work in units of 2^-1074 to include subnormals.
fn rounding_step(units : BigInt, toward_zero : Bool) -> BigInt {
  let shift = (units.bit_length() - 53).max(0)
  if toward_zero && shift > 0 && units == 1N << (shift + 52) {
    1N << (shift - 1)
  } else {
    1N << shift
  }
}

///|
fn consistent_change(before : Double, after : Double, change : Double) -> Bool {
  if before == 0.0 || after == 0.0 {
    return after - before == change
  }
  if (after > before && change <= 0.0) || (after < before && change >= 0.0) {
    return false
  }
  let a = binary_units(before)
  let b = binary_units(after)
  let c = binary_units(change)
  let gap = b - a - c
  if gap == 0N {
    return true
  }
  let positive = gap > 0N
  let bound = rounding_step(b, positive) +
    rounding_step(a, !positive) +
    rounding_step(c.abs(), positive != (change > 0.0))
  let twice = gap.abs() << 1
  // At the common endpoint all three roundings must be ties to even.
  twice < bound ||
  (
    twice == bound &&
    (
      (
        before.reinterpret_as_int64() |
        after.reinterpret_as_int64() |
        change.reinterpret_as_int64()
      ) &
      1L
    ) ==
    0L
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
  if !finite(change) ||
    !consistent_change(base_reserve, stressed_reserve, change) {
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
  let base_units = base.reserve_units()
  let total = rounded_sum(base_units, "reserve total overflow")
  let out : Array[StressResult] = []
  for age in 0..<pattern.factors.length() {
    // A single changed factor affects each eligible ultimate exactly once.
    // Use the requested shock itself, not (1 + shock) - 1.
    let mut change = 0N
    for row in base.origins {
      if row.age <= age {
        let delta = checked_product(row.ultimate, shock, "sensitivity change")
        ignore(checked(row.ultimate + delta, "stressed ultimate overflow"))
        ignore(
          checked(pattern.cdf[row.age] * (1.0 + shock), "stressed CDF overflow"),
        )
        change += binary_units(delta)
      }
    }
    let amount = rounded_sum(change, "sensitivity change overflow")
    let scenario = rounded_sum(base_units + change, "stressed total overflow")
    out.push(stress_result("age-\{age}", total, scenario, amount))
  }
  out
}
