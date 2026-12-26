///|
// Every finite binary64 is an integer multiple of 2^-1074. Use that grid
// only for cancellation-prone sums and products; never round their operands
// to decimal strings. Callers validate finiteness before conversion.
fn binary_units(x : Double) -> BigInt {
  if x == 0.0 {
    return 0N
  }
  let bits = x.abs().reinterpret_as_int64()
  let exp = (bits >> 52).to_int()
  let units = if exp == 0 {
    BigInt::from_int64(bits)
  } else {
    BigInt::from_int64((bits & 0xFFFFFFFFFFFFFL) | 0x10000000000000L) <<
    (exp - 1)
  }
  if x < 0.0 {
    -units
  } else {
    units
  }
}

///|
priv enum Midpoint {
  ToEven
  Upward
  Downward
}

///|
// Convert units / 2^scale (scale >= 1074) once. Keep the top 53 bits,
// including a possible carry into the exponent. At the bottom of the
// range the least significant bit always has weight 2^-1074.
fn rounded_magnitude(mag : BigInt, scale : Int32, tie : Midpoint) -> Double {
  if mag.is_zero() {
    return 0.0
  }
  let drop = (mag.bit_length() - 53).max(scale - 1074)
  let mut significand = (mag >> drop).to_int64()
  if drop > 0 {
    let half_bit = (mag >> (drop - 1)).to_int64() & 1L
    let round_up = match tie {
      ToEven => (significand & 1L) != 0L
      Upward => true
      Downward => false
    }
    if half_bit != 0L && (mag >> (drop - 1) << (drop - 1) != mag || round_up) {
      significand += 1L
    }
  }
  let exponent = drop - scale + 1074
  if exponent > 2045 {
    return 0x7FF0000000000000L.reinterpret_as_double()
  }
  ((exponent.to_int64() << 52) + significand).reinterpret_as_double()
}

///|
fn rounded_units(units : BigInt, scale : Int32) -> Double raise RunoffError {
  let result = rounded_magnitude(units.abs(), scale, ToEven)
  if !finite(result) || (result == 0.0 && !units.is_zero()) {
    raise Numerical("difference outside Double range")
  }
  if units < 0N {
    -result
  } else {
    result
  }
}

///|
// Monetary sums stay on the common binary64 grid until each public total
// is rounded once. Even a term below half an ulp can change the eventual
// result (including the transition from the largest finite value to infinity).
fn rounded_sum(units : BigInt, context : String) -> Double raise RunoffError {
  rounded_units(units, 1074) catch {
    Numerical(_) => raise Numerical(context)
    err => raise err
  }
}

///|
fn rounded_totals(
  values : Array[BigInt],
  context : String,
) -> Array[Double] raise RunoffError {
  let result = []
  for x in values {
    result.push(rounded_sum(x, context))
  }
  result
}
