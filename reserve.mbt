///|
#derive(Debug)
pub(all) struct OriginEstimate {
  origin : Int32
  age : Int32
  latest : Double
  ultimate : Double
  reserve : Double
}

///|
pub extend OriginEstimate with @debug.Debug::{to_repr}

///|
/// Full estimate carries the selected pattern for reproducible cash flows.
struct Estimate {
  origins : Array[OriginEstimate]
  pattern : Pattern
  estimator : String
}

///|
// Keep the modeled reserve itself, even when latest + reserve rounds to latest.
fn from_reserves(
  triangle : Triangle,
  pattern : Pattern,
  reserves : Array[Double],
  estimator : String,
) -> Estimate raise RunoffError {
  let origins : Array[OriginEstimate] = []
  for i in 0..<triangle.order() {
    let age = triangle.order() - i - 1
    let latest = triangle.rows[i][age]
    let reserve = reserves[i]
    let ultimate = checked(latest + reserve, "ultimate overflow")
    origins.push({ origin: i, age, latest, ultimate, reserve, })
  }
  { origins, pattern, estimator, }
}

///|
pub fn chain_ladder(
  triangle : Triangle,
  pattern : Pattern,
) -> Estimate raise RunoffError {
  compatible(triangle, pattern)
  let out : Array[Double] = []
  for i in 0..<triangle.order() {
    let age = triangle.order() - i - 1
    out.push(
      checked_product(
        triangle.rows[i][age],
        pattern.excess[age],
        "chain-ladder reserve",
      ),
    )
  }
  from_reserves(triangle, pattern, out, "chain-ladder")
}

///|
pub fn Estimate::origins(self : Estimate) -> Array[OriginEstimate] {
  self.origins.copy()
}

///|
pub fn Estimate::estimator(self : Estimate) -> String {
  self.estimator
}

///|
pub fn Estimate::total_latest(self : Estimate) -> Double raise RunoffError {
  let mut total = 0N
  for row in self.origins {
    total += binary_units(row.latest)
  }
  rounded_sum(total, "latest total overflow")
}

///|
pub fn Estimate::total_ultimate(self : Estimate) -> Double raise RunoffError {
  let mut total = 0N
  for row in self.origins {
    total += binary_units(row.ultimate)
  }
  rounded_sum(total, "ultimate total overflow")
}

///|
fn Estimate::reserve_units(self : Estimate) -> BigInt {
  let mut total = 0N
  for row in self.origins {
    total += binary_units(row.reserve)
  }
  total
}

///|
pub fn Estimate::total_reserve(self : Estimate) -> Double raise RunoffError {
  rounded_sum(self.reserve_units(), "reserve total overflow")
}

///|
fn compatible(triangle : Triangle, pattern : Pattern) -> Unit raise RunoffError {
  if triangle.order() != pattern.order() {
    raise Shape("pattern and triangle order differ")
  }
}

///|
pub fn Estimate::pattern(self : Estimate) -> Pattern {
  self.pattern
}
