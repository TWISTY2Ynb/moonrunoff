///|
pub fn diagnostics_json(
  triangle : Triangle,
  pattern : Pattern,
) -> String raise RunoffError {
  diagnostics_report(triangle, pattern, None, None)
}

///|
fn diagnostics_report(
  triangle : Triangle,
  pattern : Pattern,
  selection : RequestSelection?,
  trace : Map[String, Json]?,
) -> String raise RunoffError {
  let observed = pair_diagnostics(triangle, pattern)
  let summary = residual_summary(observed)
  let pairs : Array[Json] = []
  let fitted : Array[PairDiagnostic] = []
  for row in observed {
    let pair : Map[String, Json] = {
      "origin": Json::Json(row.origin),
      "age": Json::Json(row.age),
      "base": Json::Json(row.base),
      "observed": Json::Json(row.observed),
      "expected": Json::Json(row.expected),
      "residual": Json::Json(row.residual),
      "ratio": Json::Json(row.ratio),
    }
    if selection is Some(selected) {
      let reason = selected.reason(row)
      pair["selection_reason"] = Json::string(reason)
      pair["used_for_fit"] = Json::Json(reason == "fitted")
      if reason == "fitted" {
        fitted.push(row)
      }
    }
    pairs.push(Json::object(pair))
  }
  if trace is Some(info) {
    info["fit"] = if fitted.is_empty() {
      Json::null()
    } else {
      let fit = residual_summary(fitted)
      Json::object({
        "count": Json::Json(fit.pairs),
        "mae": Json::Json(fit.mean_absolute_residual),
        "rmse": Json::Json(fit.root_mean_square_residual),
      })
    }
  }
  stringify_report(
    {
      "scope": Json::string("all_observed"),
      "schema": Json::string("moonrunoff/diagnostics/v1"),
      "pairs": Json::Json(pairs),
      "count": Json::Json(summary.pairs),
      "zero_bases": Json::Json(summary.zero_bases),
      "mae": Json::Json(summary.mean_absolute_residual),
      "rmse": Json::Json(summary.root_mean_square_residual),
      "maximum_absolute_residual": Json::Json(summary.maximum_absolute_residual),
    },
    trace,
  )
}

///|
pub fn backtest_json(cells : Array[HoldoutCell]) -> String raise RunoffError {
  let score = backtest_score(cells)
  let rows : Array[Json] = []
  for cell in cells {
    rows.push(
      Json::object({
        "cutoff": Json::Json(cell.cutoff),
        "origin": Json::Json(cell.origin),
        "age": Json::Json(cell.age),
        "predicted": Json::Json(cell.predicted),
        "observed": Json::Json(cell.observed),
        "error": Json::Json(cell.error),
      }),
    )
  }
  Json::object({
    "schema": Json::string("moonrunoff/backtest/v1"),
    "cells": Json::Json(rows),
    "count": Json::Json(score.count),
    "bias": Json::Json(score.bias),
    "mae": Json::Json(score.mean_absolute_error),
    "rmse": Json::Json(score.root_mean_square_error),
    "wape": Json::Json(score.weighted_absolute_percentage_error),
  }).stringify()
}

///|
pub fn stress_json(results : Array[StressResult]) -> String raise RunoffError {
  stress_report(results, None)
}

///|
fn stress_report(
  results : Array[StressResult],
  trace : Map[String, Json]?,
) -> String raise RunoffError {
  if results.is_empty() || results.length() > 127 {
    raise Shape("stress report requires 1..127 scenarios")
  }
  let rows : Array[Json] = []
  for row in results {
    let expected = stress_result(
      row.name,
      row.base_reserve,
      row.stressed_reserve,
    )
    if expected.change != row.change ||
      expected.relative_change != row.relative_change {
      raise Value("inconsistent stress change or relative change")
    }
    rows.push(
      Json::object({
        "name": Json::Json(row.name),
        "base_reserve": Json::Json(row.base_reserve),
        "stressed_reserve": Json::Json(row.stressed_reserve),
        "change": Json::Json(row.change),
        "relative_change": Json::Json(row.relative_change),
      }),
    )
  }
  stringify_report(
    {
      "schema": Json::string("moonrunoff/stress/v1"),
      "scenarios": Json::Json(rows),
    },
    trace,
  )
}

///|
/// Coordinate CSV result, numeric-only cells safe for downstream CSV readers.
pub fn Estimate::to_csv(self : Estimate) -> String {
  let lines = ["origin,age,latest,ultimate,reserve"]
  for row in self.origins {
    lines.push(
      "\{row.origin},\{row.age},\{row.latest},\{row.ultimate},\{row.reserve}",
    )
  }
  lines.join("\n") + "\n"
}
