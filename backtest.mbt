///|
#derive(Debug)
pub(all) struct HoldoutCell {
  cutoff : Int32
  origin : Int32
  age : Int32
  predicted : Double
  observed : Double
  error : Double
}

///|
pub extend HoldoutCell with @debug.Debug::{to_repr}

///|
/// Fit solely to calendar<=cutoff; predict the next observed diagonal.
/// New origins with no observation at cutoff are excluded.
pub fn holdout(
  triangle : Triangle,
  cutoff : Int32,
  average~ : Average = Volume,
) -> Array[HoldoutCell] raise RunoffError {
  if cutoff < 1 || cutoff >= triangle.order() - 1 {
    raise Shape("holdout cutoff must be 1..order-2")
  }
  let historical = triangle.at_calendar(cutoff)
  let (fitted, growth, _) = select_growth(historical, average~)
  let out : Array[HoldoutCell] = []
  for origin in 1..<=cutoff {
    let age = cutoff - origin + 1
    let base = historical.rows[origin][age - 1]
    // Round the forecast once. Scoring uses this published prediction,
    // unlike diagnostics that measure the unrounded model residual.
    let multiplier = factor_units(fitted[age - 1].factor, growth[age - 1])
    let predicted = rounded_units(binary_units(base) * multiplier, 2148)
    let observed = triangle.rows[origin][age]
    out.push({
      cutoff,
      origin,
      age,
      predicted,
      observed,
      error: predicted - observed,
    })
  }
  out
}

///|
pub fn rolling_holdout(
  triangle : Triangle,
  average~ : Average = Volume,
) -> Array[HoldoutCell] raise RunoffError {
  if triangle.order() < 3 {
    raise Shape("rolling holdout requires at least order three")
  }
  let out : Array[HoldoutCell] = []
  for cutoff in 1..<(triangle.order() - 1) {
    for cell in holdout(triangle, cutoff, average~) {
      out.push(cell)
    }
  }
  out
}

///|
#derive(Debug)
pub(all) struct BacktestScore {
  count : Int32
  bias : Double
  mean_absolute_error : Double
  root_mean_square_error : Double
  weighted_absolute_percentage_error : Double?
}

///|
pub extend BacktestScore with @debug.Debug::{to_repr}

///|
pub fn backtest_score(
  cells : Array[HoldoutCell],
) -> BacktestScore raise RunoffError {
  if cells.is_empty() {
    raise Shape("cannot score an empty holdout")
  }
  if cells.length() > 8001 {
    raise Shape("too many holdout cells")
  }
  let seen : Map[Int32, Bool] = Map([])
  // Opposing residuals can cancel at several scales, in any order.
  let mut bias = 0N
  let mut absolute = 0.0
  let squares : ScaledSquares = { scale: 0.0, sum: 0.0, }
  let mut observed = 0.0
  for c in cells {
    if c.cutoff < 1 ||
      c.cutoff > 126 ||
      c.origin < 1 ||
      c.origin > c.cutoff ||
      c.age != c.cutoff + 1 - c.origin {
      raise Shape("invalid holdout coordinate")
    }
    let key = c.cutoff * 128 + c.origin
    if seen.contains(key) {
      raise Shape("duplicate holdout coordinate")
    }
    seen[key] = true
    nonnegative(c.predicted, "holdout prediction must be finite nonnegative")
    nonnegative(c.observed, "holdout observed must be finite nonnegative")
    let err = checked(c.predicted - c.observed, "nonfinite holdout error")
    if c.error != err {
      raise Value("holdout error differs from prediction minus observation")
    }
    bias += binary_units(err)
    absolute = checked(absolute + err.abs(), "holdout absolute error overflow")
    squares.add(err)
    observed = checked(observed + c.observed, "holdout observed total overflow")
  }
  let count = cells.length().to_double()
  {
    count: cells.length(),
    bias: checked_ratio(rounded_units(bias, 1074), count, "bias"),
    mean_absolute_error: checked_ratio(absolute, count, "mean absolute error"),
    root_mean_square_error: squares.rms(count),
    weighted_absolute_percentage_error: if observed == 0.0 {
      None
    } else {
      Some(checked_ratio(absolute, observed, "WAPE"))
    },
  }
}

///|
// Neumaier compensation retains a small term between opposite large values.
priv struct SignedSum {
  mut sum : Double
  mut correction : Double
}

///|
fn SignedSum::add(self : SignedSum, x : Double) -> Unit raise RunoffError {
  let total = checked(self.sum + x, "signed sum overflow")
  let lost = if self.sum.abs() >= x.abs() {
    self.sum - total + x
  } else {
    x - total + self.sum
  }
  self.correction += lost
  self.sum = total
}

///|
fn SignedSum::value(self : SignedSum) -> Double raise RunoffError {
  checked(self.sum + self.correction, "corrected sum overflow")
}
