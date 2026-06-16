# Environment — capture host

Also **withheld** from the model. Copied into every capture's
`context/`.

## Deployment

- Single-host docker compose under the upstream OTel demo's
  `docker-compose.yml`, with `deploy/docker-compose.override.yaml`
  layered to mount our collector config + expose flagd-ui.
- All services run on one host; there is no real distributed
  failure, just simulated failures injected via flagd.

## Collector

- `otel/opentelemetry-collector-contrib` (whatever tag the
  upstream demo pins).
- Config: `deploy/otelcol-eval.yaml`, mounted in place of the
  default upstream config.
- Eval pipelines tee every signal to `file/{traces,logs,metrics}`
  exporters writing OTLP JSON to `/data/eval/` inside the
  container, mapped to the repo's `data/eval/` on the host.

## Receivers ON in default config

- `otlp` (gRPC + HTTP) — from instrumented services
- `hostmetrics` — for `process.cpu.utilization` etc.

## Receivers OFF in default config

- `kafkametrics` — would emit `messaging.kafka.consumer.lag`,
  making scenario #2 RCA-easy. Off by default.
- `k8sobjects` — would emit k8s events as logs. Not applicable
  to docker-compose runs.

## Why this is withheld

Scenario diagnoses that depend on "I would need
`messaging.kafka.consumer.lag` to confirm broker congestion" are
graded as **correct** under the default config. Disclosing this
env file would tell the model which receivers are on/off, which
collapses the discrimination test. The eval may choose to show
it; the capture provides it so the eval has the choice.
