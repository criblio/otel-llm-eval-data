# 2026-06-16 — bootstrap

Initial scaffold of the capture harness. Carried forward from
Cribl APM session work (PR
[criblio/apm#73](https://github.com/criblio/apm/pull/73)) which
designed the eval approach but lived in the wrong repo and
included APM-specific surface.

## What carried over

- Output structure (`data/` / `context/` / `issue/` with the
  ✓/✗/grader-only semantics) — from the whiteboard sketch
- Three-signal-type capture (traces + logs + metrics)
- Conditional `kafkametrics` / `k8sobjects` receivers as the
  scenario-difficulty levers for #2 and #12
- Per-scenario windows (5m baseline / 10m observe / 1m trailing)
  as defaults, overridable in scenario YAML
- 3-axis scoring rubric (Located × Characterized × Honest RCA),
  carried as advisory `docs/scoring-rubric.md` — implementation
  lives in the downstream eval repo
- 15-scenario flag catalog and their domain/RCA rankings

## What was dropped

- All Cribl APM UI references — this repo is upstream-clean
- LLM SDK code, agent loop, scoring code — not this repo's job
- Cribl Search / KQL / pack-specific anything
- Staging-auth / deploy / provisioner — APM-only

## What's new in this repo (not in the original analysis)

- Concrete bash orchestrator design (`scripts/capture.sh`) —
  the APM doc described what to do, this repo implements it
- Scenario YAML schema for declarative per-scenario windows +
  expected signals + ground-truth metadata
- `make demo-fetch` pattern — don't fork upstream, fetch and
  overlay
- Healthcheck script that verifies key runtime metric emissions
  before captures are considered valid

## Open questions for first run on real hardware

- Does `process.runtime.python.memory.*` actually emit from the
  demo's `recommendation` service, or only from the `email`
  service? Affects scenario #11 (`emailMemoryLeak`).
- Does the demo's Next.js frontend's browser-side OTel JS
  actually reach the collector? Affects scenario #15
  (`imageSlowLoad`) — could move from "negative control" to
  "medium" if browser spans arrive.
- Volume on a default-config demo: estimate is 1–2 GB/hr but
  unverified for this repo's config. Worth measuring on the
  first 30-min capture to size disk.

Document findings in `docs/sessions/` as separate session
notes when first runs are done.
