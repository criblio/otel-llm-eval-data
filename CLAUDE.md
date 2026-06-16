# CLAUDE.md

Claude Code-specific operational guide for this repo. For
language-agnostic onboarding read **AGENTS.md** first.

## What you're looking at

`otel-llm-eval-data` produces scenario-keyed observability
captures from the upstream OpenTelemetry demo for use by a
separate (not-in-this-repo) LLM eval harness. The capture
output structure is:

```
captures/<scenario-id>/<capture-id>/
  data/        # ✓ shown to the model under eval
  context/     # ✗ withheld — model reconstructs from telemetry
  issue/       #   grader-only ground truth
```

## When you make changes

- **Read `AGENTS.md` before scaffolding anything new.** The
  scope-line is sharp: this repo does NOT do LLM invocation,
  scoring, or model comparison. Resist scope creep.
- **Don't vendor upstream OTel demo.** `make demo-fetch`
  downloads it. If something needs patching, do it via
  `deploy/docker-compose.override.yaml`, not by forking.
- **Keep the orchestrator as `bash` + standard tools.** No
  Python, no Node — this matches the eval's "standard Linux
  tools" framing and keeps the VM dependency surface minimal.
- **Test changes by running an actual capture** before
  declaring done. The error modes are subtle (missing
  emissions, sampling, timestamp-window slicing bugs) and
  unit-testable only weakly. `make capture
  SCENARIO=paymentFailure` is the smoke test.

## Capture timing — design assumption

Each scenario YAML declares `baseline_window` /
`observation_window` / `trailing_window`. Defaults are
5 min / 10 min / 1 min. Reasoning is in `docs/design.md` —
short version: the baseline gives the model a comparison
window for chip-style "is this elevated?" reasoning, the
observation window has to outlast the scenario's natural
period (bimodal pauses, leak ramps), and the trailing
window catches the resolved state.

## Scenarios that depend on collector receivers

Two scenarios change difficulty based on receiver wiring:

- **#2 kafkaQueueProblems** — `kafkametrics` receiver
  emits `messaging.kafka.consumer.lag` → RCA-easy
- **#12 failedReadinessProbe** — `k8sobjects` receiver
  emits k8s events as logs → RCA-easy

The default config in `deploy/otelcol-eval.yaml` leaves
both **off** so these stay as honest "what telemetry
would you need?" tests of epistemic discipline. Document
any toggle change.

## What's intentionally absent

- **Vendor SDKs** — no `anthropic`, no `openai`, no
  `google-generativeai`.
- **Scoring rubric implementation** — `docs/scoring-rubric.md`
  describes it but the implementation belongs to the eval
  repo.
- **Per-model output paths** — `runs/<model>/` is the eval
  repo's concern.
- **CI** — manual VM workflow for now.

## Useful Bash idioms used here

- All scripts source `scripts/lib.sh` for shared helpers
  (timestamp formatting, error handling, jq runners).
- Bash `set -euo pipefail` is required at the top of every
  script.
- Timestamps are nanoseconds (`date +%s%N`) for OTLP
  alignment; ISO-8601 UTC for capture IDs.

## Memory for future sessions

If you're a future Claude session opening this repo cold,
read in this order: `README.md` → `AGENTS.md` → this file →
`docs/design.md`. After that, the source code is small
enough to read directly. ~200 lines of bash drives the
whole thing.
