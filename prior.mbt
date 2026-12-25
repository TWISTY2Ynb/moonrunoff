///|
fn validate_prior(prior : Array[Double], n : Int32) -> Unit raise RunoffError {
  if prior.length() != n {
    raise Shape("prior count differs from triangle order")
  }
  for x in prior {
    nonnegative(x, "priors must be finite and nonnegative")
  }
}

///|
/// Prior is expected ultimate, not premium. No fitted exposure assumptions.
pub fn bornhuetter_ferguson(
  triangle : Triangle,
  pattern : Pattern,
  prior : Array[Double],
) -> Estimate raise RunoffError {
  prior_estimate(triangle, pattern, prior, "bornhuetter-ferguson")
}

///|
fn prior_estimate(
  triangle : Triangle,
  pattern : Pattern,
  prior : Array[Double],
  estimator : String,
) -> Estimate raise RunoffError {
  compatible(triangle, pattern)
  validate_prior(prior, triangle.order())
  let out : Array[Double] = []
  for i in 0..<triangle.order() {
    let age = triangle.order() - i - 1
    let cdf = pattern.cdf[age]
    let reserve = checked_product(
      prior[i],
      pattern.excess[age] / cdf,
      "BF reserve",
    )
    out.push(reserve)
  }
  from_reserves(triangle, pattern, out, estimator)
}

///|
/// Conceptual iteration zero is the prior; the public API starts at one.
/// Each subsequent iteration feeds the previous ultimate into BF.
pub fn benktander(
  triangle : Triangle,
  pattern : Pattern,
  prior : Array[Double],
  iterations~ : Int32 = 2,
) -> Estimate raise RunoffError {
  compatible(triangle, pattern)
  validate_prior(prior, triangle.order())
  if iterations < 1 || iterations > 1000 {
    raise Value("Benktander iterations must be 1..1000")
  }
  let mut current = prior
  for _ in 1..<iterations {
    current = bornhuetter_ferguson(triangle, pattern, current).origins.map(fn(
      r,
    ) {
      r.ultimate
    })
  }
  prior_estimate(triangle, pattern, current, "benktander")
}
