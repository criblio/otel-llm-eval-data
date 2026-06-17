#!/usr/bin/env bash
# Flatten OTLP JSON batches (one batch per line) into one record per
# line with service.name promoted to a top-level field.
#
# Usage:
#   scripts/flatten-otlp.sh traces  < traces.ndjson  > traces.flat.ndjson
#   scripts/flatten-otlp.sh logs    < logs.ndjson    > logs.flat.ndjson
#   scripts/flatten-otlp.sh metrics < metrics.ndjson > metrics.flat.ndjson
#
# Why pre-flatten: per docs/design.md, every harness query keys on
# service.name. Pre-flattening turns "filter spans for payment" from a
# 5-line nested jq into `grep '"service":"payment"'`.

source "$(dirname "$0")/lib.sh"

require_tools jq

case "${1:-}" in
  traces)
    jq -c '
      .resourceSpans[]? as $rs
      | ($rs.resource.attributes[]?
          | select(.key=="service.name")
          | .value.stringValue) as $svc
      | $rs.scopeSpans[]?
      | .scope as $scope
      | .spans[]?
      | . + {
          service: $svc,
          scope_name: $scope.name,
          duration_ms: (((.endTimeUnixNano | tonumber) - (.startTimeUnixNano | tonumber)) / 1000000)
        }
    '
    ;;
  logs)
    jq -c '
      .resourceLogs[]? as $rl
      | ($rl.resource.attributes[]?
          | select(.key=="service.name")
          | .value.stringValue) as $svc
      | $rl.scopeLogs[]?
      | .logRecords[]?
      | . + { service: $svc }
    '
    ;;
  metrics)
    # Metrics are messier: each metric has one of gauge / sum / histogram
    # data points. Emit one row per data point, with metric_name +
    # metric_type promoted.
    jq -c '
      .resourceMetrics[]? as $rm
      | ($rm.resource.attributes[]?
          | select(.key=="service.name")
          | .value.stringValue) as $svc
      | $rm.scopeMetrics[]?
      | .metrics[]? as $m
      | ($m | (
          if has("gauge")     then .gauge.dataPoints     | map(. + {metric_type:"gauge"})
          elif has("sum")     then .sum.dataPoints       | map(. + {metric_type:"sum"})
          elif has("histogram") then .histogram.dataPoints | map(. + {metric_type:"histogram"})
          elif has("exponentialHistogram") then .exponentialHistogram.dataPoints | map(. + {metric_type:"exp_histogram"})
          elif has("summary") then .summary.dataPoints   | map(. + {metric_type:"summary"})
          else [] end
        )) as $dps
      | $dps[]
      | . + { service: $svc, metric_name: $m.name }
    '
    ;;
  *)
    err "Usage: $0 traces|logs|metrics  (reads stdin, writes stdout)"
    ;;
esac
