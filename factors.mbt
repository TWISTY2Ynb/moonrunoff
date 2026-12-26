///|
/// Three classical paired-observation estimators, without automatic trimming.
#derive(Eq, Debug)
pub(all) enum Average {
  Volume
  Simple
  Regression
}

///|
pub extend Average with @debug.Debug::{to_repr}

///|
/// One development period's transparent fitted statistics.
#derive(Debug)
pub(all) struct FactorStat {
  age : Int32
  factor : Double
  pairs : Int32
  skipped_zero : Int32
  numerator : Double
  denominator : Double
}

///|
pub extend FactorStat with @debug.Debug::{to_repr}

///|
fn selection_start(n : Int32, age : Int32, recent : Int32) -> Int32 {
  if recent > 0 && n - age - 1 > recent {
    n - age - 1 - recent
  } else {
    0
  }
}

///|
fn estimate_pair_column(
  triangle : Triangle,
  age : Int32,
  average : Average,
  excluded : Map[(Int32, Int32), Bool],
  recent : Int32,
) -> (FactorStat, Double) raise RunoffError {
  let n = triangle.order()
  let mut numerator_units = 0N
  let mut denominator_units = 0N
  let mut increase_units = 0N
  let mut grew = false
  let mut pairs = 0
  let mut skipped_zero = 0
  let start = selection_start(n, age, recent)
  // Preserve raw statistics in the usual range. For extreme columns divide
  // both coordinates by one common scale BEFORE multiplying each pair.
  let mut scale = 1.0
  let mut largest = 0.0
  let mut weight_units = 0N
  if average == Regression {
    let mut high = 0.0
    for i in start..<(n - age - 1) {
      let x = triangle.rows[i][age]
      if x == 0.0 || excluded.contains((i, age)) {
        continue
      }
      largest = largest.max(x)
      high = high.max(triangle.rows[i][age + 1])
    }
    if largest > 0.0 && (largest < 1.0e-145 || high > 1.0e145) {
      scale = largest
    }
  }
  for i in start..<(n - age - 1) {
    if excluded.contains((i, age)) {
      continue
    }
    let x = triangle.rows[i][age]
    let y = triangle.rows[i][age + 1]
    if x == 0.0 {
      skipped_zero = skipped_zero + 1
      continue
    }
    let (top, bottom) = match average {
      Volume => (y, x)
      Simple => (checked(y / x, "individual ratio overflow"), 1.0)
      Regression =>
        (
          checked(regression_term(x, y, scale), "regression product overflow"),
          checked(x / scale * (x / scale), "regression square overflow"),
        )
    }
    // Accumulate the paired differences before either large sum is rounded.
    grew = grew || y > x
    let delta = match average {
      Volume => y - x
      Simple => (y - x) / x
      Regression => {
        // Use a dimensionless sum even when the public diagnostics report
        // raw products. The increment can be much smaller than x².
        let w = x / largest
        weight_units += binary_units(w * w)
        regression_term(x, y - x, largest)
      }
    }
    increase_units += binary_units(checked(delta, "factor increase overflow"))
    numerator_units += binary_units(top)
    denominator_units += binary_units(bottom)
    pairs = pairs + 1
  }
  let numerator = rounded_sum(numerator_units, "factor numerator overflow")
  let denominator = rounded_sum(
    denominator_units, "factor denominator overflow",
  )
  let increase = rounded_sum(increase_units, "factor increase overflow")
  if pairs == 0 || denominator <= 0.0 {
    raise Selection("no usable positive-base pair for development period")
  }
  let growth = checked(
    increase /
    (if average == Regression {
      rounded_sum(weight_units, "regression weight overflow")
    } else {
      denominator
    }),
    "factor growth overflow",
  )
  if grew && growth < 2.2250738585072014e-308 {
    raise Numerical("factor growth underflow")
  }
  let factor = if growth < 1.0 {
    1.0 + growth
  } else {
    checked(numerator / denominator, "factor division overflow")
  }
  (
    { age, factor, pairs, skipped_zero, numerator, denominator, },
    compatible_growth(factor, growth),
  )
}

///|
/// Fit all observed development periods using all available pairs.
pub fn development_factors(
  triangle : Triangle,
  average~ : Average = Volume,
) -> Array[FactorStat] raise RunoffError {
  let out : Array[FactorStat] = []
  for age in 0..<(triangle.order() - 1) {
    out.push(estimate_pair_column(triangle, age, average, Map([]), 0).0)
  }
  out
}

///|
pub extend Average with Eq::{not_equal, equal}

///|
// Evaluate xy / scale² without first erasing a very small x / scale.
fn regression_term(x : Double, y : Double, scale : Double) -> Double {
  let w = x / scale
  if w < 2.2250738585072014e-308 {
    let shift = 1.3407807929942597e154
    return x * shift / scale * (y / shift / scale)
  }
  let z = y / scale
  if finite(z) {
    w * z
  } else {
    w * y / scale
  }
}
