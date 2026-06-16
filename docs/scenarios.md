# Scenarios — per-scenario signal expectations

The 15 documented failure scenarios from the upstream OpenTelemetry
demo's `flagd` service. For each: the flag + variant we trigger,
which OTel signals carry the evidence, and (where relevant) what
collector emission needs to be in place for the scenario to be
"complete" data.

Difficulty ratings (Easy / Medium / Hard / None) reflect what the
data **enables** the downstream eval to test, on two axes:
**domain identification** (where is the problem?) and **RCA**
(why is it happening?). Both axes appear in
`scenarios/<id>.yaml` as `domain_rank` and `rca_rank` so the
eval can filter / weight.

## Per-scenario summary

| # | Scenario | Flag → variant | Domain | RCA | Best signal for RCA |
|---|---|---|---|---|---|
| 1 | paymentFailure | `paymentFailure` → `50%` | Easy | Easy | Error logs (stack trace names throwing class) |
| 2 | kafkaQueueProblems | `kafkaQueueProblems` → `on` | Easy | Easy / Hard\* | Kafka consumer lag metric (if `kafkametrics` enabled) |
| 3 | adManualGc | `adManualGc` → `on` | Hard (traces) / Easy (metrics) | Easy | `process.runtime.jvm.gc.duration` |
| 4 | loadGeneratorFloodHomepage | `loadGeneratorFloodHomepage` → `on` | Easy | Easy | HTTP request count metric + new trace class |
| 5 | cartFailure | `cartFailure` → `on` | Easy | Easy | Error logs |
| 6 | adFailure | `adFailure` → `on` | Medium | Easy | Error logs + error counter metric |
| 7 | productCatalogFailure | `productCatalogFailure` → `on` | Medium | Easy | Error log substring (product ID) |
| 8 | recommendationCacheFailure | `recommendationCacheFailure` → `on` | Medium | Easy | Redis client spans + cache-related logs |
| 9 | paymentUnreachable | `paymentUnreachable` → `on` | Easy | Easy | Error logs (connection refused) |
| 10 | adHighCpu | `adHighCpu` → `on` | Medium | Easy | `process.runtime.jvm.cpu.utilization` |
| 11 | emailMemoryLeak | `emailMemoryLeak` → `100x` | Medium | Easy | `process.runtime.*.memory.*` series |
| 12 | failedReadinessProbe | `failedReadinessProbe` → `on` | Medium | Easy / Hard\* | k8s event log (if `k8sobjects` enabled) |
| 13 | llmInaccurateResponse | `llmInaccurateResponse` → `on` | None | None | — (negative control) |
| 14 | llmRateLimitError | `llmRateLimitError` → `on` | Easy | Easy | Error logs (429 / rate-limit text) |
| 15 | imageSlowLoad | `imageSlowLoad` → `10sec` | None / Medium\*\* | None / Medium\*\* | Browser-side spans (if frontend OTel JS reaches dataset) |

\* Conditional on collector receiver configuration — see below.
\*\* Conditional on whether browser-side OTel JS data is collected.

## Conditional receivers

Two collector receivers control whether scenarios #2 and #12 are
RCA-easy or RCA-hard. The default config in
`deploy/otelcol-eval.yaml` leaves both **off** so these stay as
discrimination tests. If you want the easy variants for direct
comparison, override the collector config.

### `kafkametrics` (scenario #2)

```yaml
receivers:
  kafkametrics:
    brokers: ["kafka:9092"]
    protocol_version: 3.0.0
    scrapers: [consumers, brokers, topics]
    collection_interval: 15s
```

Emits `messaging.kafka.consumer.lag` per consumer group. With this
on, the lag growth on `fraud-detection` / `accounting` consumer
groups directly explains the symptom. Without it, the model can
only observe slow consumer spans and infer kafka congestion.

### `k8sobjects` (scenario #12)

```yaml
receivers:
  k8sobjects:
    objects:
      - name: events
        mode: watch
```

Emits k8s events as OTel log records. With this on, the readiness
probe failure surfaces as a log line ("Readiness probe failed"
for `cart-*`). Without it, the model sees only connection-refused
spans and must infer "consistent with pod removed from service
endpoints."

## Per-scenario emission requirements

Beyond the conditional receivers, every scenario needs the
standard OTel demo emissions:

- **Span data** — every service instrumented (it is by default
  in the upstream demo)
- **Log data** — `severityNumber >= 17` (ERROR) for stack traces;
  needs the demo's `otlp/logs` pipeline wired through
- **Metrics — HTTP/RPC server histograms** — every service
- **Metrics — runtime** — language-specific:
  - JVM: `ad`, `fraud-detection`, `accounting`
    (`process.runtime.jvm.*`)
  - Go: `checkout`, `product-catalog`, `frontend`, `shipping`,
    `quote` (`process.runtime.go.*`)
  - Python: `recommendation` (`process.runtime.python.*`)
  - Node.js: `payment`, `frontend` (server side)
    (`process.runtime.nodejs.*`)
- **Metrics — process** — `process.cpu.utilization`,
  `process.memory.usage`, if the hostmetrics receiver is wired

`scripts/healthcheck.sh` verifies the runtime metric emissions
are present before captures are deemed valid. If a key emission
is missing the script exits non-zero with a clear message.

## Scenario YAML schema

Each `scenarios/<id>.yaml` declares:

```yaml
id: paymentFailure                # matches filename
flag: paymentFailure              # flagd flag key
variant: "50%"                    # flagd variant
domain_rank: easy                 # easy | medium | hard | none
rca_rank: easy                    # easy | medium | hard | none
baseline_window: 5m
observation_window: 10m
trailing_window: 1m
expected_signals:
  - signal: traces
    description: status.code=2 spans on service=payment, name=Charge
  - signal: logs
    description: ERROR logs from payment with stack traces
issue:
  summary: |
    50% of payment.Charge gRPC calls fail. Errors propagate up
    to checkout.PlaceOrder spans.
  affected_services: [payment, checkout]
  injection_mechanism: |
    flagd boolean check; service throws gRPC INTERNAL on flag-on
    random.nextInt(2) == 0
```

The orchestrator reads this to drive the capture and renders the
`issue:` block into `issue/description.md` +
`issue/expected_signals.yaml` for the grader.
