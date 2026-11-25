# speech-v1 bundle — start here

Reusable **Hungarian ↔ German speech pipeline contract** plus a stateless Python 3.12
broker and a deterministic fixture smoke harness for a native SwiftUI iPhone app.

This bundle is *not* the app: it owns the wire contract, the broker, the client adapter
contract, the fixtures and the evidence. It contains no SwiftUI screens and no app build.

## The decision document

👉 **[ADR-001 — Hungarian ↔ German real-time speech translation](adr/0001-speech-translation.md)**
(dated 2026-11-24; providers, turn lifecycle, wire contract, deadlines, privacy, build
pins, open gates). Read it first — everything below implements or verifies it.

## What is here

| Path | What it is | Read it when |
|---|---|---|
| [`adr/0001-speech-translation.md`](adr/0001-speech-translation.md) | ADR-001: decisions, provider matrix, budgets, consent/retention, gates | you need the *why* |
| [`../contracts/speech-v1.openapi.yaml`](../contracts/speech-v1.openapi.yaml) | REST contract: session/challenge, session, translate, synthesize, healthz, WSS upgrade (`x-websocket`) | you implement the client or a proxy |
| [`../contracts/speech-v1.events.json`](../contracts/speech-v1.events.json) | JSON Schema 2020-12 for every WSS frame + transport limits as data | you generate client models |
| [`../contracts/speech-v1.errors.json`](../contracts/speech-v1.errors.json) | Closed error registry (code → stage, HTTP status, close code, retryable, static message) | you map errors to UI |
| [`../contracts/speech-v1.client-adapter.md`](../contracts/speech-v1.client-adapter.md) | Normative client adapter contract + 24 test vectors (`[B]`/`[A]`/`[P]`) | you write the SwiftUI/AVFoundation adapters |
| [`../services/speech-broker/`](../services/speech-broker/) | FastAPI broker: app code, providers, Dockerfile, smoke harness | you run, review or deploy it |
| [`../tests/`](../tests/) | 152 tests (contract drift, turn lifecycle, auth, MT stage, translator adapter, App Attest, SDK surface, log hygiene, fixtures) | you verify the contract |
| [`../tests/fixtures/`](../tests/fixtures/) | Synthetic, non-personal PCM fixtures + manifest + generator + client proof builder | you replay or extend the fixtures |
| [`evidence/smoke-evidence.json`](evidence/smoke-evidence.json) | Machine-readable run: 27 scenarios / 87 assertions, versions, digests, cloud status | you need the actual result |
| [`EVIDENCE.md`](EVIDENCE.md) | Human summary of what was verified, how to replay, and what is **not** verified | you are QC |
| [`HANDOFF.md`](HANDOFF.md) | Integration boundaries, artifact paths, open provisioning gates | you are the app lane or the delivery lead |
| [`evidence/versions.md`](evidence/versions.md) | Resolved interpreter/package versions for both environments | you reproduce the run |

## 60-second replay

```bash
# Python 3.12 with services/speech-broker/requirements-dev.txt installed
python3 -m pytest tests -q                              # 145 passed, 3 skipped (lean env)
python3 services/speech-broker/scripts/smoke.py \
    --fixtures tests/fixtures --out docs/evidence/smoke-evidence.json   # 27/27 scenarios
python3 tests/fixtures/generate_audio.py --check         # fixtures match the generator
```

With `requirements-cloud.txt` installed as well the same suite is `152 passed` (the three
skips are Table Storage and Azure-SDK surface tests that need those packages).

## The one thing to internalise

Everything in this bundle that says "pass" is **fixture evidence**: deterministic
simulators, no Azure, no App Attest, no iPhone. Cloud providers, App Attest provisioning
and every iPhone timing number are **open gates** listed in
[`HANDOFF.md`](HANDOFF.md#open-gates) and §11 of the ADR. A green run here is a contract
verdict, never a provider or device verdict.
