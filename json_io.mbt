///|
fn parse_json_bounded(
  text : String,
  request~ : Bool = false,
) -> Json raise RunoffError {
  if text.length() > 1048576 {
    raise Parse("JSON input exceeds 1 Mi code units")
  }
  // Bound containers before parsing; RC1 deprecates the parser depth label.
  // Quotes and escaped quotes must not turn string contents into containers.
  let mut depth = 0
  let mut quoted = false
  let mut escaped = false
  for ch in text {
    if quoted {
      if escaped {
        escaped = false
      } else if ch == '\\' {
        escaped = true
      } else if ch == '"' {
        quoted = false
      }
    } else if ch == '"' {
      quoted = true
    } else if ch == '[' || ch == '{' {
      depth += 1
      if depth > 16 {
        raise Parse("JSON nesting depth exceeds 16")
      }
    } else if ch == ']' || ch == '}' {
      depth -= 1
    }
  }
  let parsed = @json.parse(
    text[:],
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    _ => raise Parse("invalid JSON syntax, duplicate key or nesting depth")
  }
  if request && parsed is Object(fields) {
    validate_integer_controls(fields)
  }
  reject_underflow(parsed)
  parsed
}

///|
// A signed zero is valid, but a nonzero decimal lost during conversion is not.
fn reject_underflow(value : Json) -> Unit raise RunoffError {
  match value {
    Number(n, repr=Some(token)) if n == 0.0 =>
      for c in token {
        if c == 'e' || c == 'E' {
          break
        }
        if c >= '1' && c <= '9' {
          raise Parse("nonzero JSON number underflows Double")
        }
      }
    Array(items) =>
      for item in items {
        reject_underflow(item)
      }
    Object(fields) =>
      for (_, v) in fields {
        reject_underflow(v)
      }
    _ => ()
  }
}

///|
fn json_rows(value : Json) -> Array[Array[Double]] raise RunoffError {
  let rows : Array[Array[Double]] = @json.from_json(value) catch {
    _ => raise Parse("triangle must contain numeric arrays")
  }
  rows
}

///|
/// Bare JSON array-of-arrays, without hidden origin labels or coercion.
pub fn Triangle::from_json(
  text : String,
  incremental~ : Bool = false,
) -> Triangle raise RunoffError {
  let rows = json_rows(parse_json_bounded(text))
  if incremental {
    Triangle::from_incremental(rows)
  } else {
    Triangle::new(rows)
  }
}

///|
pub fn Triangle::to_json(
  self : Triangle,
  incremental~ : Bool = false,
) -> String {
  let rows = if incremental { self.incremental() } else { self.cumulative() }
  Json::Json(rows).stringify()
}

///|
pub fn Pattern::to_json(self : Pattern) -> String {
  let fields : Map[String, Json] = {
    "factors": Json::Json(self.factors),
    "tail": Json::Json(self.tail),
  }
  if self.growth != self.factors.map(fn(f) { f - 1.0 }) {
    fields["factor_excess"] = Json::Json(self.growth)
  }
  if self.tail_growth() != self.tail - 1.0 {
    fields["tail_excess"] = Json::Json(self.tail_growth())
  }
  Json::object(fields).stringify()
}

///|
pub fn Pattern::from_json(text : String) -> Pattern raise RunoffError {
  match parse_json_bounded(text) {
    Object(fields) => {
      for (key, _) in fields {
        if !["factors", "tail", "factor_excess", "tail_excess"].contains(key) {
          raise Parse("unknown pattern field")
        }
      }
      let factors : Array[Double] = match fields.get("factors") {
        Some(v) =>
          @json.from_json(v) catch {
            _ => raise Parse("factors must be a number array")
          }
        None => raise Parse("missing factors")
      }
      let tail : Double = match fields.get("tail") {
        Some(v) =>
          @json.from_json(v) catch {
            _ => raise Parse("tail must be numeric")
          }
        None => raise Parse("missing tail")
      }
      check_factor_count(factors)
      let growth : Array[Double] = match fields.get("factor_excess") {
        None => factors.map(fn(f) { f - 1.0 })
        Some(v) =>
          @json.from_json(v) catch {
            _ => raise Parse("factor_excess must be a number array")
          }
      }
      let tail_growth : Double = optional_field(
        fields,
        "tail_excess",
        tail - 1.0,
      )
      make_pattern(factors, growth, tail, tail_growth~)
    }
    _ => raise Parse("pattern must be a JSON object")
  }
}

///|
/// Versioned result schema uses zero-based origins, ages and calendars.
pub fn Estimate::to_json(self : Estimate) -> String raise RunoffError {
  self.reserve_report(None)
}

///|
fn Estimate::reserve_report(
  self : Estimate,
  trace : Map[String, Json]?,
) -> String raise RunoffError {
  let rows : Array[Json] = []
  for row in self.origins {
    rows.push(
      Json::object({
        "origin": Json::Json(row.origin),
        "age": Json::Json(row.age),
        "latest": Json::Json(row.latest),
        "ultimate": Json::Json(row.ultimate),
        "reserve": Json::Json(row.reserve),
      }),
    )
  }
  let payments : Array[Json] = []
  for row in self.payments() {
    payments.push(
      Json::object({
        "origin": Json::Json(row.origin),
        "age": Json::Json(row.age),
        "calendar": Json::Json(row.calendar),
        "amount": Json::Json(row.amount),
        "is_tail": Json::Json(row.is_tail),
      }),
    )
  }
  stringify_report(
    {
      "schema": Json::Json("moonrunoff/v1"),
      "estimator": Json::Json(self.estimator),
      "origins": Json::Json(rows),
      "payments": Json::Json(payments),
      "total_latest": Json::Json(self.total_latest()),
      "total_ultimate": Json::Json(self.total_ultimate()),
      "total_reserve": Json::Json(self.total_reserve()),
    },
    trace,
  )
}
