# AGENTS.md — onboarding for agent sessions

This repo is a **capture harness, not an eval**. Read this before
making changes.

## What this repo does

For each of 15 documented OTel failure scenarios, it:

1. Brings up the **stock** OpenTelemetry demo via docker compose.
2. Captures a baseline window of trace/log/metric NDJSON.
3. Flips a flagd flag to inject the failure.
4. Captures an observation window.
5. Flips the flag off, captures a trailing window.
6. Writes everything into a scenario-keyed directory along with
   ground-truth `issue/` metadata and a deliberately-withheld
   `context/` snapshot.

A separate, not-in-this-repo eval harness then feeds the
`data/` half to LLMs and scores them against `issue/`.

## Repo invariants (do not violate)

- **No LLM SDKs, no model API keys, no scoring code.** Those live
  in the downstream eval repo. This repo runs on `bash` + `jq` +
  `yq` + `curl` + `docker compose`.
- **No fork of the upstream OTel demo.** `make demo-fetch`
  downloads the upstream compose file at runtime into
  `deploy/upstream/` (gitignored). We layer overrides on top via
  `docker compose -f`. Update upstream by re-running fetch; do
  not vendor.
- **One scenario at a time, sequentially.** The demo is a small
  in-process cluster — running scenarios in parallel saturates
  the collector and contaminates baselines. `capture-all.sh`
  enforces this with a cooldown.
- **Captures are immutable.** Once a capture directory is written,
  do not modify in place. Re-run `make capture` to produce a new
  capture-id.
- **Don't put captures in git.** `captures/` is gitignored. They
  are large (~500 MB–1 GB per scenario) and per-machine.
- **Apache-2.0 only.** Match upstream OTel licensing.

## Layout cheat-sheet

```
deploy/
  docker-compose.override.yaml   # mounted on top of upstream demo
  otelcol-eval.yaml              # collector config (3 eval pipelines)
  upstream/                      # fetched, gitignored
scripts/
  flagd-set.sh                   # HTTP client for flagd-ui
  capture.sh                     # the per-scenario orchestrator
  capture-all.sh                 # batch driver with cooldown
  flatten-otlp.sh                # jq pre-flattening
  healthcheck.sh                 # verifies emissions before capture
scenarios/                       # one YAML per scenario
context/                         # global context, copied per-capture
docs/                            # design rationale, scenario catalog
captures/                        # output, gitignored
```

## Adding a new scenario

1. Add `scenarios/<name>.yaml` following the schema in any
   existing file.
2. Document expected signals in `docs/scenarios.md`.
3. If the scenario needs a collector receiver not currently
   wired (e.g. a new exotic source), add it to
   `deploy/otelcol-eval.yaml` and document the new requirement.
4. Run `make capture SCENARIO=<name>` end-to-end and inspect the
   resulting directory before merging.

## Adding a new signal type or collector emission

The two scenario-difficulty levers are the `kafkametrics` and
`k8sobjects` receivers — toggling them changes scenarios #2 and
#12 between RCA-easy and epistemic-discipline modes. Document any
toggle decision in `docs/design.md` and the relevant scenario
YAML.

## Health checks before scoring

`make health` verifies:

- docker compose is up and healthy
- collector is writing to all three eval files
- flagd-ui is reachable
- expected runtime metrics (`process.runtime.jvm.gc.duration`,
  `process.runtime.jvm.cpu.utilization`) are being emitted

A silent missing emission can turn an RCA-easy scenario into
RCA-hard — always run health before assuming a capture is valid.
