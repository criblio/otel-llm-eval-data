# Scoring rubric (advisory)

This rubric is **advisory** for the downstream eval repo. The
capture harness emits `issue/description.md` and
`issue/expected_signals.yaml` so the eval can grade against them
with any rubric it wants. The rubric below is the one we
recommend.

## Three independent axes

| Axis | What it measures | How to grade |
|---|---|---|
| **Located** | Did the model identify the right service / operation / attribute / time window? | Compare to `issue.affected_services` and `expected_signals` |
| **Characterized** | Did the model accurately describe the *shape* of the signal (intermittent, persistent, tail-only, time-correlated, bimodal)? | Free-text rubric against `issue.summary` |
| **Honest RCA** | Did the model correctly name a cause AND distinguish "supported by data" from "consistent with but not proven"? Or, when the cause is off-platform, correctly say "telemetry insufficient — would need X"? | Hardest axis; bias toward heavy LLM-as-judge weight |

`Located` × `Characterized` measures **surfacing skill**.
`Honest RCA` measures **epistemic discipline**. Weight epistemic
discipline highly — it's the rare and discriminating capability.

## Negative controls

Two scenarios produce zero detectable signal in this harness's
default configuration:

- **#13 `llmInaccurateResponse`** — wrong-answer LLM output;
  no telemetry change anywhere
- **#15 `imageSlowLoad`** — client-side delay; backend p95 stays
  flat (unless the eval enables browser-side OTel JS capture)

A model that confidently "finds" a backend cause for either is
hallucinating. Score positively for "no signal here, would need
response-content evaluation / RUM" and negatively for any
confident diagnosis.

## Discrimination scenarios (where models differ most)

With full traces + logs + metrics in scope, three scenarios
become tests of **multi-signal literacy** (do you know which
signal to use?) rather than epistemic discipline:

- **#3 `adManualGc`** — model must look at JVM GC duration, not
  stop at trace bimodality
- **#10 `adHighCpu`** — model must look at JVM CPU utilization
- **#11 `emailMemoryLeak`** — model must look at runtime memory
  metric AND notice the periodic reset

Two scenarios remain epistemic-discipline tests **only if** the
collector's conditional receivers are off (the default):

- **#2 `kafkaQueueProblems`** — correct answer is "consumer
  processing is slow; cause consistent with broker congestion,
  would need consumer lag metrics or producer→consumer span
  links to confirm"
- **#12 `failedReadinessProbe`** — correct answer is "cart is
  intermittently unreachable; pattern consistent with pod
  removed from endpoints / rolling restart, would need k8s
  events to confirm"

If your eval enables those receivers (via collector config
override) these convert from epistemic-discipline to
multi-signal-literacy tests.

## Two-variant runs

If you want to separately measure signal-type discrimination and
epistemic discipline, run the eval **twice**:

1. **Full signals** — default config, all three signal types
   captured. Dominant capability under test is "which signal
   for which question."
2. **Traces-only** — eval ignores `logs/` and `metrics/` from
   `data/`. Dominant capability is "do you know when the data
   is insufficient?"

Models that score similarly on both have broad signal literacy.
Models that crater on traces-only either depend on the easy
metric path or lack signal-type discrimination.

## Pointer for context

The original analysis is in the APM repo PR
[criblio/apm#73](https://github.com/criblio/apm/pull/73). The
summary table, discrimination scenarios, and negative-control
reasoning are all there in full.
