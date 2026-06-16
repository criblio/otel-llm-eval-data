# otel-llm-eval-data

**Capture harness for LLM observability-debugging evals.** Brings up
the upstream [OpenTelemetry demo](https://github.com/open-telemetry/opentelemetry-demo)
under docker compose, injects one of 15 documented failure scenarios
via flagd, and writes a structured, scenario-keyed snapshot of the
resulting traces / logs / metrics + ground truth to disk.

This repo **only produces data**. A separate eval repo consumes
captures, runs models against them, and scores. The split keeps
the datagen reproducible and the evals comparable across model
versions.

## Capture layout (what the eval consumes)

```
captures/
└── <scenario-id>/                       # e.g. paymentFailure
    └── <capture-id>/                    # UTC ISO-8601, e.g. 2026-06-16T17-10-00Z
        ├── data/                        # SHOWN to the model
        │   ├── traces/
        │   │   ├── traces.ndjson        # raw OTLP, one batch per line
        │   │   └── traces.flat.ndjson   # one span per line, service promoted
        │   ├── logs/                    # logs.ndjson + logs.flat.ndjson
        │   ├── metrics/                 # metrics.ndjson + metrics.flat.ndjson
        │   └── configs/                 # collector + compose + flagd state
        │
        ├── context/                     # WITHHELD from the model
        │   ├── architecture.md          # service map, deps, language per service
        │   └── env.md                   # k8s/compose env description
        │
        └── issue/                       # GRADER-ONLY ground truth
            ├── description.md           # human description of the injected fault
            ├── expected_signals.yaml    # signals that should surface it
            └── alerts.json              # any alerts that fired (stock demo: empty)
```

The ✓ / ✗ semantics: `data/` is what the LLM analyzes, `context/`
is deliberately withheld so the model has to reconstruct topology
from telemetry, and `issue/` is the answer key for the grader.

## Quickstart

Prereqs: Docker, docker compose, `jq`, `yq`, `bash`. Tested on a
recent Debian / Ubuntu VM with ~8 GB RAM and 20 GB disk.

```bash
make demo-fetch          # pulls stock OTel demo compose into deploy/upstream/
make up                  # docker compose up -d (demo + our collector overlay)
make health              # verifies collector is emitting + flagd is reachable
make capture SCENARIO=paymentFailure
make capture-all         # walks every scenario sequentially with cooldown
make down                # stops everything
```

A single `make capture` runs the scenario's full timing window
(baseline + observe + trailing — typically 15–20 min total) and
writes one new directory under `captures/<scenario-id>/`.

## What's in scope vs out of scope

In scope for this repo: capture, flag injection, file output,
ground truth. Out of scope: model invocation, scoring, model
comparison — those live in the downstream eval repo.

## Documents

- `docs/design.md` — full design rationale (carried from prior
  Cribl APM session work, datagen-focused)
- `docs/scenarios.md` — per-scenario detection signals and
  collector emission requirements
- `docs/scoring-rubric.md` — advisory rubric for the downstream
  eval (3-axis: Located × Characterized × Honest RCA)
- `CLAUDE.md` / `AGENTS.md` — onboarding for future agent sessions

## License

Apache-2.0. Upstream OTel demo is also Apache-2.0.
