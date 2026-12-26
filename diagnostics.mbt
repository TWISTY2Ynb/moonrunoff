///|
#derive(Debug)
pub(all) struct PairDiagnostic {
  origin : Int32
  age : Int32
  base : Double
  observed : Double
  expected : Double
  residual : Double
  ratio : Double?
}

///|
pub extend PairDiagnostic with @debug.Debug::{to_repr}

///|
/// Raw residuals are descriptive, not Mack standard errors.
pub fn pair_diagnostics(
  triangle : Triangle,
  pattern : Pattern,
) -> Array[PairDiagnostic] raise RunoffError {
  compatible(triangle, pattern)
  let out : Array[PairDiagnostic] = []
  for age in 0..<(triangle.order() - 1) {
    let multiplier = factor_units(pattern.factors[age], pattern.growth[age])
    for origin in 0..<(triangle.order() - age - 1) {
      let base = triangle.rows[origin][age]
      let observed = triangle.rows[origin][age + 1]
      // Never subtract a rounded prediction: even a factor well above
      // one can hide a whole unit of error when multiplied by a large base.
      let product = binary_units(base) * multiplier
      let expected = rounded_units(product, 2148)
      let residual = rounded_units(
        (binary_units(observed) << 1074) - product,
        2148,
      )
      let ratio = if base == 0.0 {
        None
      } else {
        Some(checked(observed / base, "diagnostic ratio overflow"))
      }
      out.push({ origin, age, base, observed, expected, residual, ratio, })
    }
  }
  out
}

///|
#derive(Debug)
pub(all) struct FitSummary {
  pairs : Int32
  zero_bases : Int32
  mean_absolute_residual : Double
  root_mean_square_residual : Double
  maximum_absolute_residual : Double
}

///|
pub extend FitSummary with @debug.Debug::{to_repr}

///|
pub fn fit_summary(
  triangle : Triangle,
  pattern : Pattern,
) -> FitSummary raise RunoffError {
  residual_summary(pair_diagnostics(triangle, pattern))
}

///|
// A common maximum keeps every squared ratio finite. Sum the normalized
// terms on one grid, rather than rescaling the running sum in input order.
fn scaled_rms(
  values : Array[Double],
  maximum : Double,
) -> Double raise RunoffError {
  if maximum == 0.0 {
    return 0.0
  }
  let mut squares = 0N
  for v in values {
    let r = v / maximum
    squares += binary_units(r * r)
  }
  let sum = rounded_sum(squares, "normalized squares overflow")
  checked_product(
    maximum,
    (sum / values.length().to_double()).sqrt(),
    "root mean square error",
  )
}

///|
fn residual_summary(
  pairs : Array[PairDiagnostic],
) -> FitSummary raise RunoffError {
  let mut zero_bases = 0
  let mut units = 0N
  let mut maximum = 0.0
  for row in pairs {
    if row.base == 0.0 {
      zero_bases += 1
    }
    let a = row.residual.abs()
    units += binary_units(a)
    if a > maximum {
      maximum = a
    }
  }
  let absolute = rounded_sum(units, "absolute residual sum overflow")
  let count = pairs.length().to_double()
  {
    pairs: pairs.length(),
    zero_bases,
    mean_absolute_residual: checked_ratio(
      absolute, count, "mean absolute residual",
    ),
    root_mean_square_residual: scaled_rms(
      pairs.map(fn(p) { p.residual }),
      maximum,
    ),
    maximum_absolute_residual: maximum,
  }
}
