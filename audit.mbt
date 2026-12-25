///|
// Only the request layer knows how a pattern was obtained. Never infer a fit
// from numerical agreement with an explicit or overridden factor.
priv struct RequestSelection {
  pattern : Pattern
  explicit : Bool
  recent : Int32
  omit : Map[(Int32, Int32), Bool]
  excluded : Array[(Int32, Int32)]
  overrides : Array[(Int32, Double)]
  stats : Array[FactorStat]
}

///|
fn RequestSelection::reason(
  self : RequestSelection,
  row : PairDiagnostic,
) -> String {
  if self.explicit {
    return "explicit"
  }
  if self.stats[row.age].pairs == 0 {
    return "override"
  }
  if row.origin < selection_start(self.pattern.order(), row.age, self.recent) {
    return "outside_window"
  }
  if self.omit.contains((row.origin, row.age)) {
    return "excluded"
  }
  if row.base == 0.0 {
    return "zero_base"
  }
  "fitted"
}

///|
fn RequestSelection::trace(
  self : RequestSelection,
  fields : Map[String, Json],
  incremental : Bool,
) -> Map[String, Json] raise RunoffError {
  let info : Map[String, Json] = {
    "source": Json::string(if self.explicit { "explicit" } else { "selected" }),
    "incremental": Json::Json(incremental),
    "factors": Json::Json(self.pattern.factors),
    "tail": Json::Json(self.pattern.tail),
  }
  if !self.explicit {
    let average : String = optional_field(fields, "average", "volume")
    info["factor_excess"] = Json::Json(self.pattern.growth)
    info["average"] = Json::string(average)
    info["recent"] = Json::Json(self.recent)
    info["excluded"] = Json::Json(self.excluded)
    info["overrides"] = Json::Json(self.overrides)
    info["pairs_by_age"] = Json::Json(self.stats.map(fn(s) { s.pairs }))
    info["skipped_zero_by_age"] = Json::Json(
      self.stats.map(fn(s) { s.skipped_zero }),
    )
  }
  for key in ["prior", "exposure"] {
    if fields.get(key) is Some(v) {
      info[key] = v
    }
  }
  info
}

///|
fn stringify_report(
  report : Map[String, Json],
  trace : Map[String, Json]?,
) -> String {
  if trace is Some(info) {
    report["audit"] = Json::object(info)
  }
  Json::object(report).stringify()
}
