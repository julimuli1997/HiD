# Hungarian ↔ German speech pipeline — contract & broker bundle

Deliverable of `t_cec4ab1b`. A reusable, versioned speech pipeline for a single native
SwiftUI iPhone app: one wire contract, one stateless broker, one deterministic smoke
harness, and the evidence that says exactly what was and was not verified.

**Start at [`docs/INDEX.md`](docs/INDEX.md) → [`docs/adr/0001-speech-translation.md`](docs/adr/0001-speech-translation.md).**

```
docs/INDEX.md                     entry point (links the ADR)
docs/adr/0001-speech-translation.md   ADR-001: providers, lifecycle, budgets, privacy, gates
docs/EVIDENCE.md                  what ran, in which interpreter, and what did not
docs/HANDOFF.md                   integration boundaries, artifact paths, open gates
docs/evidence/                    smoke-evidence.json + resolved versions
contracts/speech-v1.openapi.yaml  REST + WSS-upgrade contract
contracts/speech-v1.events.json   WSS frame schema (2020-12) + transport limits
contracts/speech-v1.errors.json   closed error registry
contracts/speech-v1.client-adapter.md  client adapter contract + 24 test vectors
services/speech-broker/           FastAPI broker, Dockerfile, smoke harness
tests/                            152 tests + synthetic fixtures (14 PCM files) + fixtures client
```

## Replay

```bash
python3 -m pytest tests -q                    # 145 passed, 3 skipped (lean) / 152 passed (with Azure SDKs)
python3 services/speech-broker/scripts/smoke.py \
        --fixtures tests/fixtures --out docs/evidence/smoke-evidence.json   # 27/27
python3 tests/fixtures/generate_audio.py --check                        # fixtures are reproducible
```

Requires CPython 3.12 with `services/speech-broker/requirements-dev.txt`
(and optionally `requirements-cloud.txt` for the Azure SDK surface tests).

## Honest scope

This tree contains **no app**: no Xcode project, no SwiftUI screens, no AVFoundation code.
Cloud providers, App Attest provisioning and every iPhone latency number are **open gates**
(`docs/HANDOFF.md §5`). Every "pass" here is a *contract* verdict produced by deterministic
fixtures — never provider or device evidence.
