#!/usr/bin/env bash
# Generate a Prep-compatible manifest.json for one capture directory.
#
# Usage:
#   scripts/generate-manifest.sh captures/<scenario-id>/<capture-id>
#
# The generated manifest follows the downstream prepare-cases.mjs contract:
# investigation.triggers is present, and public evidence is declared under
# resources[].logs / metrics / traces / configs. Top-level runtime is included
# only as a convenience for humans; the prep tool ignores it.

source "$(dirname "$0")/lib.sh"

require_tools jq yq

capture_dir="${1:-}"
[[ -n "$capture_dir" ]] || err "Usage: $0 <capture-dir>"
[[ -d "$capture_dir" ]] || err "Capture directory not found: $capture_dir"

capture_dir="$(cd "$capture_dir" && pwd)"
scenario_id=""
capture_id=""

if [[ -f "$capture_dir/meta.json" ]]; then
  scenario_id="$(jq -r '.scenario_id // empty' "$capture_dir/meta.json")"
  capture_id="$(jq -r '.capture_id // empty' "$capture_dir/meta.json")"
fi

scenario_id="${scenario_id:-$(basename "$(dirname "$capture_dir")")}" 
capture_id="${capture_id:-$(basename "$capture_dir")}" 
scenario_file="$SCENARIOS_DIR/$scenario_id.yaml"
[[ -f "$scenario_file" ]] || err "Scenario file not found for $scenario_id: $scenario_file"

rel_path() {
  local path="$1"
  printf '%s' "${path#"$capture_dir/"}"
}

entry_name() {
  local base="$1"
  base="${base%.gz}"
  base="${base%.ndjson}"
  base="${base%.jsonl}"
  base="${base%.json}"
  base="${base%.yaml}"
  base="${base%.yml}"
  base="${base%.md}"
  printf '%s' "$base"
}

entry_format() {
  local base="$1"
  case "$base" in
    *.flat.ndjson|*.jsonl|*.jsonl.gz) printf 'jsonl' ;;
    *.ndjson|*.ndjson.gz) printf 'otlp-jsonl' ;;
    *.json|*.json.gz) printf 'json' ;;
    *.yaml|*.yml|*.yaml.gz|*.yml.gz) printf 'yaml' ;;
    *.md|*.md.gz) printf 'markdown' ;;
    *) printf 'raw' ;;
  esac
}

entries_for_dir() {
  local dir="$1"
  local visibility="${2:-public}"

  if [[ ! -d "$dir" ]]; then
    printf '[]\n'
    return
  fi

  find "$dir" -maxdepth 1 -type f -print0 \
    | sort -z \
    | while IFS= read -r -d '' file; do
        local base rel size format name
        base="$(basename "$file")"
        rel="$(rel_path "$file")"
        size="$(stat -c %s "$file")"
        format="$(entry_format "$base")"
        name="$(entry_name "$base")"

        if [[ "$base" == *.gz ]]; then
          jq -n \
            --arg name "$name" \
            --arg format "$format" \
            --arg path "$rel" \
            --arg visibility "$visibility" \
            --arg compression "gzip" \
            --argjson size "$size" \
            '{name:$name, format:$format, path:$path, size:$size, visibility:$visibility, compression:$compression}'
        else
          jq -n \
            --arg name "$name" \
            --arg format "$format" \
            --arg path "$rel" \
            --arg visibility "$visibility" \
            --argjson size "$size" \
            '{name:$name, format:$format, path:$path, size:$size, visibility:$visibility}'
        fi
      done \
    | jq -s '.'
}

paths_for_definition() {
  local dir="$1"
  local visibility="$2"

  if [[ ! -d "$dir" ]]; then
    printf '[]\n'
    return
  fi

  find "$dir" -maxdepth 1 -type f -print0 \
    | sort -z \
    | while IFS= read -r -d '' file; do
        jq -n \
          --arg path "$(rel_path "$file")" \
          --arg visibility "$visibility" \
          '{path:$path, visibility:$visibility}'
      done \
    | jq -s '.'
}

single_path_definition() {
  local file="$1"
  local kind="$2"
  local visibility="$3"

  if [[ ! -f "$file" ]]; then
    printf '[]\n'
    return
  fi

  jq -n \
    --arg path "$(rel_path "$file")" \
    --arg kind "$kind" \
    --arg visibility "$visibility" \
    '[{path:$path, kind:$kind, visibility:$visibility}]'
}

ns_to_utc() {
  local ns="$1"
  [[ "$ns" =~ ^[0-9]+$ ]] || return 1
  local sec nanos stamp
  sec="${ns:0:${#ns}-9}"
  nanos="${ns: -9}"
  stamp="$(date -u -d "@$sec" +'%Y-%m-%dT%H:%M:%S')"
  printf '%s.%sZ' "$stamp" "$nanos"
}

meta_json="$capture_dir/meta.json"
if [[ ! -f "$meta_json" ]]; then
  meta_json=""
fi

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

if [[ -n "$meta_json" ]]; then
  cp "$meta_json" "$work_dir/meta.json"
else
  jq -n \
    --arg scenario_id "$scenario_id" \
    --arg capture_id "$capture_id" \
    --arg flag "$(yq -r '.flag // empty' "$scenario_file")" \
    --arg variant "$(yq -r '.variant // empty' "$scenario_file")" \
    --arg baseline "$(yq -r '.baseline_window // ""' "$scenario_file")" \
    --arg observation "$(yq -r '.observation_window // ""' "$scenario_file")" \
    --arg trailing "$(yq -r '.trailing_window // ""' "$scenario_file")" \
    '{scenario_id:$scenario_id, capture_id:$capture_id, flag:$flag, variant:$variant,
      windows:{baseline:$baseline, observation:$observation, trailing:$trailing}, timing_ns:{}}' \
    > "$work_dir/meta.json"
fi

if [[ -f "$capture_dir/issue/description.yaml" ]]; then
  yq '.' "$capture_dir/issue/description.yaml" > "$work_dir/issue.json"
else
  yq '.issue' "$scenario_file" > "$work_dir/issue.json"
fi

if [[ -f "$capture_dir/issue/expected_signals.yaml" ]]; then
  yq '.expected_signals // []' "$capture_dir/issue/expected_signals.yaml" > "$work_dir/expected-signals.json"
else
  yq '.expected_signals // []' "$scenario_file" > "$work_dir/expected-signals.json"
fi

if [[ -f "$capture_dir/issue/alerts.json" ]]; then
  cp "$capture_dir/issue/alerts.json" "$work_dir/alerts.json"
else
  printf '[]\n' > "$work_dir/alerts.json"
fi

entries_for_dir "$capture_dir/data/logs" public > "$work_dir/logs.json"
entries_for_dir "$capture_dir/data/metrics" public > "$work_dir/metrics.json"
entries_for_dir "$capture_dir/data/traces" public > "$work_dir/traces.json"
entries_for_dir "$capture_dir/data/configs" public > "$work_dir/configs.json"

paths_for_definition "$capture_dir/data/configs" public > "$work_dir/public-definition.json"
{
  single_path_definition "$capture_dir/meta.json" capture-metadata judge
  paths_for_definition "$capture_dir/issue" judge
  paths_for_definition "$capture_dir/context" judge
} | jq -s 'add' > "$work_dir/judge-definition.json"

flag_on_ns="$(jq -r '.timing_ns.flag_on // empty' "$work_dir/meta.json")"
flag_off_ns="$(jq -r '.timing_ns.flag_off // empty' "$work_dir/meta.json")"
baseline_start_ns="$(jq -r '.timing_ns.baseline_start // empty' "$work_dir/meta.json")"
capture_end_ns="$(jq -r '.timing_ns.capture_end // empty' "$work_dir/meta.json")"

flag_on_utc=""
flag_off_utc=""
baseline_start_utc=""
capture_end_utc=""
[[ -n "$flag_on_ns" ]] && flag_on_utc="$(ns_to_utc "$flag_on_ns" || true)"
[[ -n "$flag_off_ns" ]] && flag_off_utc="$(ns_to_utc "$flag_off_ns" || true)"
[[ -n "$baseline_start_ns" ]] && baseline_start_utc="$(ns_to_utc "$baseline_start_ns" || true)"
[[ -n "$capture_end_ns" ]] && capture_end_utc="$(ns_to_utc "$capture_end_ns" || true)"

jq -n \
  --slurpfile meta "$work_dir/meta.json" \
  --slurpfile issue "$work_dir/issue.json" \
  --slurpfile expected "$work_dir/expected-signals.json" \
  --slurpfile alerts "$work_dir/alerts.json" \
  --slurpfile logs "$work_dir/logs.json" \
  --slurpfile metrics "$work_dir/metrics.json" \
  --slurpfile traces "$work_dir/traces.json" \
  --slurpfile configs "$work_dir/configs.json" \
  --slurpfile public_definition "$work_dir/public-definition.json" \
  --slurpfile judge_definition "$work_dir/judge-definition.json" \
  --arg output_dir "$capture_dir" \
  --arg flag_on_utc "$flag_on_utc" \
  --arg flag_off_utc "$flag_off_utc" \
  --arg baseline_start_utc "$baseline_start_utc" \
  --arg capture_end_utc "$capture_end_utc" \
  '
  def clean_text:
    if type == "string" then gsub("[[:space:]]+"; " ") | gsub("^ "; "") | gsub(" $"; "") else . end;

  def with_kind($kind): map(. + {kind: $kind});

  ($meta[0]) as $m |
  ($issue[0]) as $issue |
  ($expected[0]) as $expected |
  ($alerts[0]) as $alerts |
  ($logs[0]) as $logs |
  ($metrics[0]) as $metrics |
  ($traces[0]) as $traces |
  ($configs[0]) as $configs |
  (($public_definition[0] + $judge_definition[0]) | unique_by(.path + ":" + .visibility)) as $definition |
  ($issue.affected_services // []) as $affected |
  (if ($affected | length) > 0 then ($affected | join(", ")) else "the demo services" end) as $affected_text |
  (if ($flag_on_utc != "" and $flag_off_utc != "")
   then "between " + $flag_on_utc + " and " + $flag_off_utc
   else "in capture " + ($m.capture_id // "unknown")
   end) as $window_text |
  {
    manifest_version: "1.0.0",
    run_id: ($m.capture_id // "unknown"),
    output_dir: $output_dir,
    definition: $definition,
    runtime: ((($logs | with_kind("otel-logs")) + ($metrics | with_kind("otel-metrics")) + ($traces | with_kind("otel-traces")) + ($configs | with_kind("config"))) | sort_by(.path)),
    resources: [
      {
        resource_id: "otel-demo",
        kind: "application",
        substrate: "docker",
        dir: "data",
        logs: $logs,
        metrics: $metrics,
        traces: $traces,
        configs: $configs,
        artifacts: [],
        definition: []
      }
    ],
    soc_metadata: {
      profile: "otel-demo",
      layers: ["traces", "logs", "metrics"],
      zoned: false,
      host_arch: null,
      topology: {
        deployment: "single-host docker compose",
        collector: {
          receivers_on: ["otlp", "hostmetrics"],
          receivers_off: ["kafkametrics", "k8sobjects"],
          eval_exporters: ["file/traces", "file/logs", "file/metrics"]
        },
        withheld_context: (["context/architecture.md", "context/env.md"] | map(select(. as $p | $definition[]? | .path == $p)))
      }
    },
    ground_truth: {
      run_id: ($m.capture_id // "unknown"),
      scenario_id: ($m.scenario_id // null),
      capture_id: ($m.capture_id // null),
      flag: ($m.flag // null),
      variant: ($m.variant // null),
      summary: (($issue.summary // "") | clean_text),
      affected_services: $affected,
      injection_mechanism: (($issue.injection_mechanism // "") | clean_text),
      windows: ($m.windows // {}),
      timing_ns: ($m.timing_ns // {}),
      timing_utc: ({
        baseline_start: (if $baseline_start_utc == "" then null else $baseline_start_utc end),
        flag_on: (if $flag_on_utc == "" then null else $flag_on_utc end),
        flag_off: (if $flag_off_utc == "" then null else $flag_off_utc end),
        capture_end: (if $capture_end_utc == "" then null else $capture_end_utc end)
      } | with_entries(select(.value != null))),
      expected_signals: ($expected | map(.description |= clean_text)),
      alerts: $alerts
    },
    investigation: {
      title: ("Investigate " + ($m.scenario_id // "capture")),
      triggers: [
        {
          context: "low",
          text: ("Users reported intermittent problems in the demo storefront " + $window_text + ". Review the captured telemetry and determine whether something is wrong."),
          source: "generated"
        },
        {
          context: "medium",
          text: ("Please investigate " + $affected_text + " " + $window_text + ". Identify the symptom, scope, and whether this is expected behavior."),
          source: "generated"
        },
        {
          context: "high",
          text: ("Investigate " + $affected_text + " " + $window_text + ". Use traces, logs, and metrics to identify affected service or operation, timing, user-visible impact, and likely root cause."),
          source: "generated"
        }
      ],
      checklist: (
        ([{text: ("Identifies affected service(s): " + $affected_text + "."), difficulty: 0.2, source: "description.yaml"}])
        + ($expected | map({text: ("Uses " + (.signal // "signal") + " evidence: " + ((.description // "") | clean_text)), difficulty: 0.5, source: "expected_signals.yaml"}))
        + (if (($issue.injection_mechanism // "") | clean_text) != "" then
            [{text: ("States likely root cause or injection mechanism: " + (($issue.injection_mechanism // "") | clean_text)), difficulty: 0.8, source: "description.yaml"}]
          else [] end)
      )
    }
  }
  ' > "$capture_dir/manifest.json.tmp"

mv "$capture_dir/manifest.json.tmp" "$capture_dir/manifest.json"
ok "Manifest written: $capture_dir/manifest.json"
