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
  nonnegative(tail_multiplier, "tail multiplier must be finite and nonnegative")
  let xs : Array[Double] = []
  let growth : Array[Double] = []
  for i in 0..<multipliers.length() {
    nonnegative(
      multipliers[i],
      "stress multiplier must be finite and nonnegative",
    )
    let m = multipliers[i]
    let factor = checked(pattern.factors[i] * m, "stressed factor overflow")
    if m >= 1.0 && factor < 2.0 {
      let g = pattern.growth[i] * m + (m - 1.0)
      xs.push(1.0 + g)
      growth.push(g)
    } else {
      xs.push(factor)
      growth.push(factor - 1.0)
    }
  }
  make_pattern(
    xs,
    growth,
    checked(pattern.tail * tail_multiplier, "stressed tail overflow"),
  )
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
  let change : SignedSum = { sum: 0.0, correction: 0.0, }
  // Propagate differences of products instead of subtracting portfolio totals.
  let mut delta = stressed.tail - base.tail
  for row in original.origins {
    let i = row.age
    if i < base.factors.length() {
      let diff = if stressed.factors[i] < 2.0 && base.factors[i] < 2.0 {
        stressed.growth[i] - base.growth[i]
      } else {
        stressed.factors[i] - base.factors[i]
      }
      delta = if diff > 0.0 {
        base.factors[i] * delta + diff * stressed.cdf[i + 1]
      } else {
        stressed.factors[i] * delta + diff * base.cdf[i + 1]
      }
    }
    change.add(checked_product(row.latest, delta, "stress difference"))
  }
  let before = original.total_reserve()
  let after = scenario.total_reserve()
  stress_result(
    name,
    before,
    after,
    if before == 0.0 || after == 0.0 {
      after - before
    } else {
      change.value()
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
      Some(checked(change / base_reserve, "stress relative change overflow"))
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
