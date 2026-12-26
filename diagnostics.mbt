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
// Accumulate sum((x / max_abs)^2) without squaring the original magnitudes.
priv struct ScaledSquares {
  mut scale : Double
  mut sum : Double
}

///|
fn ScaledSquares::add(self : ScaledSquares, value : Double) -> Unit {
  let x = value.abs()
  if x > self.scale {
    let r = self.scale / x
    self.sum = 1.0 + self.sum * r * r
    self.scale = x
  } else if x > 0.0 {
    let r = x / self.scale
    self.sum += r * r
  }
}

///|
fn ScaledSquares::rms(
  self : ScaledSquares,
  count : Double,
) -> Double raise RunoffError {
  checked_product(
    self.scale,
    (self.sum / count).sqrt(),
    "root mean square error",
  )
}

///|
fn residual_summary(
  pairs : Array[PairDiagnostic],
) -> FitSummary raise RunoffError {
  let mut zero_bases = 0
  let mut absolute = 0.0
  let squares : ScaledSquares = { scale: 0.0, sum: 0.0, }
  let mut maximum = 0.0
  for row in pairs {
    if row.base == 0.0 {
      zero_bases += 1
    }
    let a = row.residual.abs()
    absolute = checked(absolute + a, "absolute residual sum overflow")
    squares.add(a)
    if a > maximum {
      maximum = a
    }
  }
  let count = pairs.length().to_double()
  {
    pairs: pairs.length(),
    zero_bases,
    mean_absolute_residual: checked_ratio(
      absolute, count, "mean absolute residual",
    ),
    root_mean_square_residual: squares.rms(count),
    maximum_absolute_residual: maximum,
  }
}
