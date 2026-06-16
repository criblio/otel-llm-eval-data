# Design — capture harness for LLM observability evals

This document is the carried-forward design rationale for the
capture harness. It is intentionally datagen-focused; the
broader model-comparison discussion lives in the downstream
eval repo.

Original analysis was done in the Cribl APM repo (PR #73,
session doc `2026-06-15-llm-eval-scenario-difficulty.md`). The
slimmed version is below.

## Problem framing

An eval harness wants to test "can an LLM with standard Linux
tools find observability issues in OTel telemetry?" That breaks
into:

1. **Problem-domain identification** — "what's wrong, and where?"
2. **Root-cause analysis** — "why is it happening?"

The two axes test different model skills. **Surfacing skill**
(does the model do basic enumeration: filter by status, group by
service, bucket by time, compute simple distributions?) is the
easier dimension. **Epistemic skill** (does the model know the
limits of trace-based RCA and correctly say "the cause is not in
this telemetry; would need X" rather than confabulating?) is the
rarer and more interesting one.

This repo produces the data that lets the eval test both.

## Captured signals

All three OTel signal types — traces, logs, metrics — must be in
scope. Many of the most interesting scenarios for LLM evaluation
are RCA-impossible from traces alone but trivially diagnosable
from JVM / process runtime metrics or error log stack traces:

- `process.runtime.jvm.gc.duration` → `adManualGc` becomes
  directly diagnosable
- `process.runtime.jvm.cpu.utilization` → `adHighCpu` likewise
- `process.runtime.{python,nodejs}.memory.*` → `emailMemoryLeak`
  likewise
- Error log stack traces → `paymentFailure` / `cartFailure` /
  `paymentUnreachable` get a much stronger RCA than the
  trace-only "local errors, no upstream cause"

Without metrics and logs in scope, the eval mostly tests
trace-grepping skill. With them in scope, the dominant capability
under test shifts to **signal-type discrimination** — does the
model know which signal to look at for a given question?

## Output structure (the data collection interface)

Each capture is keyed by `scenario-id` and contains three
distinct buckets corresponding to information that should be
treated differently by the downstream eval:

| Bucket | Purpose | Shown to model? |
|---|---|---|
| `data/` | The observability data the model investigates | ✓ |
| `context/` | Architecture, environment, deployment info | ✗ (withheld) |
| `issue/` | Ground-truth description of the injected fault | grader-only |

**Withholding `context/`** is a design choice. It forces the
model to reconstruct service topology, language stack, and
dependency graph from telemetry alone — which is part of the
capability worth measuring. The downstream eval may choose to
show some context for an "easier" variant; the capture provides
both so the eval has the choice.

## Capture timing

Each scenario runs through four phases:

1. **Baseline** (default 5 min, scenario-overridable) — flag
   off, demo running normally. Gives the eval a clean reference
   window for "is this elevated?" reasoning.
2. **Flag on** (default 10 min) — scenario-specific failure
   active. Long enough to surface bimodal patterns (`adManualGc`
   sawtooth) and slow ramps (`emailMemoryLeak`).
3. **Flag off** (default 1 min trailing) — flag flipped back so
   the capture includes the resolved state. Useful for testing
   whether models can detect when an incident has cleared.
4. **Slice + write** — the orchestrator reads collector NDJSON
   files, slices to the `[baseline_start, trailing_end]` window,
   and writes both raw + flattened files into the capture dir.

Per-scenario overrides live in `scenarios/<id>.yaml`. Some
scenarios need longer observation windows than the default:
`adManualGc` (bimodal — needs enough pause samples to be
visible), `emailMemoryLeak` at low rates (drift takes minutes),
and `kafkaQueueProblems` (lag has to build).

## Collector configuration choices

The single most consequential collector decision is whether to
enable **`kafkametrics`** and **`k8sobjects`** receivers. These
toggle two scenarios between RCA-easy and RCA-hard:

- `kafkametrics` on → `messaging.kafka.consumer.lag` metric →
  scenario #2 (`kafkaQueueProblems`) has a direct RCA path
- `k8sobjects` on → "Readiness probe failed" k8s events as logs
  → scenario #12 (`failedReadinessProbe`) has a direct RCA path

The default config leaves both **off** so these two scenarios
stay as honest "what telemetry would you need?" tests. The eval
repo can override by mounting a different config if it wants
the RCA-easy variant for comparison runs.

## Why bash and not Python

The orchestrator is ~200 lines of `bash` + `jq` + `yq` + `curl`
+ `docker compose`. The reasoning:

- Datagen has no LLM SDK requirement. Drop the language with the
  SDK ecosystem and the VM stays minimal.
- Matches the "standard Linux tools" framing of the eval itself
  — the capture pipeline shouldn't be more sophisticated than
  what we're testing.
- Scenario definitions are YAML; `yq` reads them. No serialization
  layer needed.

If batch scenarios eventually need parallelism or richer state
tracking, that's a fair time to revisit. For 15 scenarios run
sequentially on a single VM, bash is the right tool.

## What's deliberately absent from this repo

- **Model invocation, scoring, model comparison** — eval repo's
  concern.
- **Per-model output paths** (`runs/<model>/...`) — eval repo's
  concern.
- **Vendor LLM SDKs and API keys** — eval repo's concern.
- **A fork of the upstream demo** — we fetch and overlay.
- **CI** — manual VM workflow.

The downstream eval reads `captures/<scenario>/<capture-id>/`
directories and is free to do anything with them. The contract
between the two repos is the directory layout in this doc and
the README.

## Pointer to the original analysis

If you need the full discussion of scenario-by-scenario
detection difficulty and the model-comparison rationale, see the
APM session doc this was carried from (commit history of PR
[criblio/apm#73](https://github.com/criblio/apm/pull/73)).
