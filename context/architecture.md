# OpenTelemetry Demo — architecture

This file is the **withheld** architectural context. It is
copied into every capture's `context/` directory but **not**
shown to the LLM during the investigation phase. The eval is
testing whether models can reconstruct this topology from
telemetry.

Stock upstream OTel demo as of the latest `make demo-fetch`.
The source of truth is
[open-telemetry/opentelemetry-demo](https://github.com/open-telemetry/opentelemetry-demo);
this file paraphrases the README at a level useful for grading.

## Services (with implementation language)

| Service | Language | Role |
|---|---|---|
| frontend | TypeScript (Next.js) | Browser-facing web UI |
| frontend-proxy | Envoy | Edge proxy in front of frontend |
| load-generator | Python (Locust) | Synthetic user traffic |
| product-catalog | Go | Product CRUD over gRPC |
| cart | .NET (Redis-backed) | Cart state |
| recommendation | Python | Product recommendations |
| checkout | Go | Place order, fans out to many services |
| payment | Node.js | Charge credit card |
| shipping | Rust | Shipping cost + tracking number |
| email | Ruby | Send order confirmation emails |
| ad | Java | Ad targeting |
| accounting | .NET | Consumes orders from kafka |
| fraud-detection | Kotlin | Consumes orders from kafka |
| quote | PHP | Shipping quote |
| product-reviews | Go + LLM client | LLM-backed product reviews |

## Inter-service edges

```
              ┌─────────────┐
              │  load-gen   │
              └──────┬──────┘
                     ▼
              ┌─────────────┐
              │  frontend   │◀── browser ──
              │   -proxy    │
              └──────┬──────┘
                     ▼
              ┌─────────────┐
              │  frontend   │
              └──────┬──────┘
       ┌────────────┼────────────┬────────────┐
       ▼            ▼            ▼            ▼
┌────────────┐ ┌─────────┐ ┌──────────┐ ┌────────────┐
│   cart     │ │   ad    │ │ recomm.  │ │  product-  │
│            │ │         │ │          │ │  catalog   │
└────────────┘ └─────────┘ └──────────┘ └────────────┘
                     │
                     ▼
              ┌─────────────┐
              │  checkout   │
              └──────┬──────┘
   ┌────────┬───────┼────────┬─────────┐
   ▼        ▼       ▼        ▼         ▼
┌──────┐ ┌──────┐ ┌──────┐ ┌──────┐ ┌─────────────┐
│ cart │ │ pay  │ │ ship │ │ email│ │  kafka      │──┐
└──────┘ └──────┘ └──────┘ └──────┘ └─────────────┘  │
                                                     ▼
                                          ┌──────────────────────┐
                                          │  accounting          │
                                          │  fraud-detection     │
                                          └──────────────────────┘

       ┌─────────────────────┐
       │  product-reviews    │── (LLM API external)
       └─────────────────────┘
```

## Communication patterns

- Most inter-service calls use **gRPC**; spans carry standard
  RPC attributes.
- `checkout → kafka → accounting / fraud-detection` is the only
  asynchronous edge. Producer→consumer is via span links, not
  parent-child.
- `frontend-proxy → frontend → ...` are HTTP server spans.

## Why this is withheld

Many of the scenarios require recognizing the **shape** of an
issue from telemetry alone:

- `paymentUnreachable` — the model should infer the
  `checkout → payment` edge from spans, not from this map.
- `kafkaQueueProblems` — span links from `checkout` to
  `accounting` / `fraud-detection` are how the model identifies
  the kafka pathway.
- `productCatalogFailure` — the affected-product-ID attribute
  cluster is on `product-catalog` spans; this map only confirms
  that service exists.

Disclosing this map collapses the topology-reconstruction part
of the test. The eval repo may choose to show it for an
"easier" variant, but the default contract is to keep it under
`context/` and out of the model's prompt.
