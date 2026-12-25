///|
/// Explicit exclusions are (origin, development-age) pairs. Recent=0 uses all.
pub fn selected_factors(
  triangle : Triangle,
  average~ : Average = Volume,
  recent~ : Int32 = 0,
  excluded~ : Array[(Int32, Int32)] = [],
  overrides~ : Array[(Int32, Double)] = [],
) -> Array[FactorStat] raise RunoffError {
  select_growth(triangle, average~, recent~, excluded~, overrides~).0
}

///|
fn select_growth(
  triangle : Triangle,
  average~ : Average = Volume,
  recent~ : Int32 = 0,
  excluded~ : Array[(Int32, Int32)] = [],
  overrides~ : Array[(Int32, Double)] = [],
) -> (Array[FactorStat], Array[Double], Map[(Int32, Int32), Bool]) raise RunoffError {
  let growth : Array[Double] = []
  let n = triangle.order()
  if recent < 0 || recent > n {
    raise Selection("recent window outside 0..order")
  }
  let omit : Map[(Int32, Int32), Bool] = Map([])
  for (origin, age) in excluded {
    if age < 0 || age >= n - 1 || origin < 0 || origin >= n - age - 1 {
      raise Selection("excluded pair is not observed")
    }
    if omit.contains((origin, age)) {
      raise Selection("duplicate excluded pair")
    }
    omit[(origin, age)] = true
  }
  let manual : Map[Int32, Double] = Map([])
  for (age, factor) in overrides {
    if age < 0 || age >= n - 1 {
      raise Selection("override age outside pattern")
    }
    nonnegative(factor, "override must be finite")
    if factor < 1.0 {
      raise Selection("override factor must be at least one")
    }
    if manual.contains(age) {
      raise Selection("duplicate override age")
    }
    manual[age] = factor
  }
  let out : Array[FactorStat] = []
  for age in 0..<(n - 1) {
    match manual.get(age) {
      Some(factor) => {
        growth.push(factor - 1.0)
        out.push({
          age,
          factor,
          pairs: 0,
          skipped_zero: 0,
          numerator: 0.0,
          denominator: 0.0,
        })
      }
      None => {
        let (stat, delta) = estimate_pair_column(
          triangle, age, average, omit, recent,
        )
        out.push(stat)
        growth.push(delta)
      }
    }
  }
  (out, growth, omit)
}
